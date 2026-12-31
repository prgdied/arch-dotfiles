#!/usr/bin/env bash
# Arch Linux + niri and/or Umbriel + quickshell installer.
#
# Run from the official Arch ISO (UEFI boot), as root:
#     bash install.sh                 # interactive
#     bash install.sh answers.conf    # unattended (see answers.example.conf)
#
# Layout: GPT, 1 GiB EFI (/boot), ext4 root, ext4 /home on the rest of the disk.
# With SNAPSHOTS=yes (default) root is Btrfs instead, with snapshots (system/usr/local/bin/snapshots).
# INSTALL_MODE=home: reinstall the system of an earlier install by this script, /home stays (see "keep /home" below).
# Or (INSTALL_MODE=free, offered when a GPT disk has 30+ GiB unallocated) into the free space only,
# next to Windows or another OS: existing partitions are never touched; with an existing EFI
# partition (Windows' is often 100 MB) a 1 GiB XBOOTLDR partition holds the kernels and the EFI
# partition is mounted at /efi.
# If an offline package repo is present (OFFLINE_REPO, baked into the custom ISO),
# everything installs from it with no network. Otherwise packages are downloaded.
set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PKG_DIR="$SCRIPT_DIR/packages"
# Gruvbox Dark, except color2 (rofi's selected-row background) is faded orange instead of
# bright green so selected text stays readable (4.5:1 contrast).
THEME_FILE="$SCRIPT_DIR/themes/gruvbox-dark.json"
OFFLINE_REPO="${OFFLINE_REPO:-/opt/offline-repo}"
# Dotfiles source: a git URL or a local path to a git repo. The offline ISO sets this
# to its bundled snapshot; the public repo's copy of this script has its URL filled in.
DOTFILES_REPO="${DOTFILES_REPO:-https://github.com/prgdied/arch-dotfiles.git}"
# Where installed systems pull dotfile updates from (chezmoi update / rofi "Update"). The ISOs
# install from a bundled snapshot, so without this the new system's chezmoi would point at a path
# that only existed on the USB stick. Filled in by export-public.sh like DOTFILES_REPO.
DOTFILES_UPDATE_URL="${DOTFILES_UPDATE_URL:-https://github.com/prgdied/arch-dotfiles.git}"
LOG=/tmp/install.log
MNT=/mnt

exec > >(tee -a "$LOG") 2>&1

# ---------------------------------------------------------------- helpers
c_info=$'\e[1;34m'; c_warn=$'\e[1;33m'; c_err=$'\e[1;31m'; c_ok=$'\e[1;32m'; c_dim=$'\e[2m'; c_off=$'\e[0m'
info() { printf '%s==>%s %s\n' "$c_info" "$c_off" "$*"; }
warn() { printf '%s==> WARNING:%s %s\n' "$c_warn" "$c_off" "$*"; }
die()  { printf '%s==> ERROR:%s %s\n' "$c_err" "$c_off" "$*"; exit 1; }
trap 'die "failed at line $LINENO: $BASH_COMMAND (log: $LOG)"' ERR

ask() {  # ask VAR "Prompt" "default"  (skipped if VAR is already set)
    local var=$1 prompt=$2 def=${3:-} reply
    [[ -n "${!var:-}" ]] && return
    # unattended (answers file with ASSUME_YES=yes): take the default instead of asking
    if [[ "${ASSUME_YES:-no}" == yes && -n "$def" ]]; then printf -v "$var" '%s' "$def"; return; fi
    read -rp "$prompt${def:+ [$def]}: " reply </dev/tty
    printf -v "$var" '%s' "${reply:-$def}"
}
ask_yn() {  # ask_yn VAR "Prompt" y|n
    local var=$1; ask "$@"
    case "${!var,,}" in y|yes) printf -v "$var" yes ;; *) printf -v "$var" no ;; esac
}
ask_password() {
    local var=$1 p1 p2
    [[ -n "${!var:-}" ]] && return
    while :; do
        read -rsp "$2: " p1 </dev/tty; echo
        read -rsp "Repeat: " p2 </dev/tty; echo
        [[ -n "$p1" && "$p1" == "$p2" ]] && break
        warn "Passwords empty or different, try again."
    done
    printf -v "$var" '%s' "$p1"
}
pkgs_from() { grep -h -v -e '^\s*#' -e '^\s*$' "$@"; }
# Optional apps come in groups: "## id: description" lines in packages/apps.txt and apps-aur.txt.
app_groups() {  # "id|description" per group, in file order
    awk '/^## [a-z0-9_-]+:/ { id = $2; sub(/:$/, "", id); d = $0; sub(/^## [^:]*: */, "", d)
                               if (!seen[id]++) print id "|" d }' "$PKG_DIR/apps.txt" "$PKG_DIR/apps-aur.txt"
}
group_pkgs() {  # group_pkgs FILE id... -> the packages of those groups
    local f=$1; shift
    awk -v want=" $* " '/^## [a-z0-9_-]+:/ { id = $2; sub(/:$/, "", id); next }
                        /^[ \t]*(#|$)/ { next }
                        index(want, " " id " ") { print $1 }' "$f"
}
has_app() { [[ " ${app_sel[*]} " == *" $1 "* ]]; }
part() { [[ $DISK =~ [0-9]$ ]] && echo "${DISK}p$1" || echo "${DISK}$1"; }
in_chroot() { arch-chroot "$MNT" /bin/bash -c "$1"; }
as_user()   { arch-chroot "$MNT" runuser -u "$USERNAME" -- env HOME="/home/$USERNAME" /bin/bash -c "cd ~ && $1"; }

# ---------------------------------------------------------------- preflight
# shellcheck source=/dev/null
[[ -f "$SCRIPT_DIR/banner.sh" ]] && { source "$SCRIPT_DIR/banner.sh"; arch_banner; }
[[ $EUID -eq 0 ]] || die "run as root (from the Arch ISO)."
[[ -d /sys/firmware/efi/efivars ]] || die "not booted in UEFI mode. Enable UEFI in firmware settings."
[[ -f "$PKG_DIR/base.txt" ]] || die "package lists not found in $PKG_DIR"

if [[ -n "${1:-}" ]]; then
    [[ -f "$1" ]] || die "answers file not found: $1"
    # shellcheck source=/dev/null
    source "$1"; info "Using answers from $1"
fi

OFFLINE=no
if [[ -f "$OFFLINE_REPO/offline.db" ]]; then
    OFFLINE=yes; info "Offline package repo found at $OFFLINE_REPO, no network needed."
else
    info "Checking network..."
    curl -fsS --max-time 10 -o /dev/null https://archlinux.org || die "no network. Connect first (iwctl for Wi-Fi), or use the offline ISO."
fi
[[ -n "$DOTFILES_REPO" ]] || ask DOTFILES_REPO "Dotfiles git repo (URL or local path)" ""
[[ -n "$DOTFILES_REPO" ]] || die "no dotfiles repo given."

# ---------------------------------------------------------------- questions
# ask_until VAR "Prompt" default 'test using $REPLY' "error message"
# Interactive answers are asked again until valid; a bad value from an answers file aborts.
ask_until() {
    local var=$1 prompt=$2 def=$3 test=$4 msg=$5 preset=${!1:-}
    while :; do
        ask "$var" "$prompt" "$def"
        REPLY=${!var}
        if eval "$test"; then return; fi
        [[ -n "$preset" ]] && die "$msg (from answers file: ${!var})"
        warn "$msg"; printf -v "$var" '%s' ""
    done
}

echo
boot_disk=$(lsblk -no PKNAME "$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null)" 2>/dev/null || true)
mapfile -t disks < <(lsblk -dpno NAME,TYPE | awk '$2=="disk"{print $1}' | grep -v -E '/dev/(loop|sr|zram|mmcblk[0-9]+(boot|rpmb))' \
                      | grep -v -x "/dev/${boot_disk:-none}")
(( ${#disks[@]} )) || die "no disk found to install to."
info "Disks (the USB stick you booted from is not listed):"
for n in "${!disks[@]}"; do
    printf '  %d) %-14s %8s  %s\n' $((n+1)) "${disks[$n]}" "$(lsblk -dno SIZE "${disks[$n]}")" "$(lsblk -dno MODEL "${disks[$n]}")"
done
if [[ -z "${DISK:-}" ]]; then
    def=""; (( ${#disks[@]} == 1 )) && def=1
    ask_until DISK_N "Install to which disk? Number (what happens to it comes next)" "$def" \
        '[[ $REPLY =~ ^[0-9]+$ ]] && (( REPLY >= 1 && REPLY <= ${#disks[@]} ))' "pick a number from the list"
    DISK=${disks[$((DISK_N-1))]}
fi
[[ -b "$DISK" ]] || die "$DISK is not a block device."
disk_gib=$(( $(blockdev --getsize64 "$DISK") / 1024**3 ))

# ---- erase the whole disk (default), or install into its free space next to another OS
ESP_GUID=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
free_s=0 free_e=0 free_gib=0
if [[ $(blkid -o value -s PTTYPE "$DISK" 2>/dev/null) == gpt ]]; then
    s1=$(sgdisk -F "$DISK" 2>/dev/null | tail -1); e1=$(sgdisk -E "$DISK" 2>/dev/null | tail -1)
    if [[ $s1 =~ ^[0-9]+$ && $e1 =~ ^[0-9]+$ ]] && (( s1 > 0 && e1 > s1 )); then
        free_s=$s1 free_e=$e1 free_gib=$(( (e1 - s1 + 1) * $(blockdev --getss "$DISK") / 1024**3 ))
    fi
fi
existing_esp=$(lsblk -lnpo NAME,PARTTYPE "$DISK" 2>/dev/null | awk -v g=$ESP_GUID 'tolower($2)==g {print $1; exit}')
# Windows anywhere (NTFS / BitLocker partitions): its clock runs in local time, see below
windows=no; lsblk -lno FSTYPE 2>/dev/null | grep -q -i -x -E 'ntfs|bitlocker' && windows=yes
bitlocker=$(lsblk -lnpo NAME,FSTYPE "$DISK" 2>/dev/null | awk 'tolower($2)=="bitlocker" {print $1}' | paste -sd' ')
win_here=no; lsblk -lno FSTYPE "$DISK" 2>/dev/null | grep -q -i -x -E 'ntfs|bitlocker' && win_here=yes
linux_here=no; lsblk -lno FSTYPE "$DISK" 2>/dev/null | grep -q -x -E 'ext[234]|btrfs|xfs|f2fs|swap|crypto_LUKS|LVM2_member' && linux_here=yes
mode_preset=${INSTALL_MODE:+yes}   # set in the answers file: no extra confirmation below

# What is on the disk now, in words: "vda1  55G  Debian GNU/Linux 13 (trixie)"
part_os() {  # part_os DEV FSTYPE -> name of the system on it, or what kind of partition it is
    local m name=""
    case ${2,,} in
        ext[234]|btrfs|xfs)
            m=$(mktemp -d); local o=ro; [[ $2 == ext[34] ]] && o=ro,noload; [[ $2 == xfs ]] && o=ro,norecovery; [[ $2 == btrfs ]] && o=ro,rescue=nologreplay
            if mount -o "$o" "$1" "$m" 2>/dev/null; then
                # btrfs often keeps the system in a subvolume called @ or root
                name=$(cat "$m"/{,@/,root/}{etc,usr/lib}/os-release 2>/dev/null | sed -n 's/^PRETTY_NAME=//p' | head -1 | tr -d "\"'" || true)
                umount "$m"
            fi
            rmdir "$m"; echo "${name:-Linux files ($2)}" ;;
        ntfs)        echo "Windows (NTFS)" ;;
        bitlocker)   echo "Windows (BitLocker)" ;;
        crypto_luks) echo "encrypted Linux" ;;
        lvm2_member) echo "Linux (LVM)" ;;
        swsuspend)   echo "a hibernated Linux" ;;
        swap)        echo "swap" ;;
        vfat)        echo "boot files / FAT" ;;
        *)           echo "${2:-unknown}" ;;
    esac
}
# Room can be made here for one case: a plain ext4 partition (the usual Debian / Ubuntu / Mint install). Its own system
# can't do that while it runs from it. SHRINK_PART = the one with the most room, shrink_max = GiB it can give.
SHRINK_PART="" shrink_max=0
hibernated=no; lsblk -lno FSTYPE "$DISK" 2>/dev/null | grep -q -x swsuspend && hibernated=yes
if (( free_gib < 30 )) && [[ $hibernated == no && $(blkid -o value -s PTTYPE "$DISK" 2>/dev/null) == gpt ]]; then
    while read -r p fs; do
        [[ $fs == ext4 ]] || continue
        findmnt -rn -S "$p" >/dev/null && continue
        room=$(dumpe2fs -h "$p" 2>/dev/null | awk -F: '/^Block count/{c=$2} /^Free blocks/{f=$2} /^Block size/{b=$2}
            END {used=(c-f)*b; keep=used/10; if (keep<5*2^30) keep=5*2^30; printf "%d", (c*b-used-keep)/2^30}')
        [[ $room =~ ^[0-9]+$ ]] || continue     # it keeps what it uses + 10%, at least 5 GiB free
        if (( room >= 30 && room > shrink_max )); then SHRINK_PART=$p shrink_max=$room; fi
    done < <(lsblk -lnpo NAME,FSTYPE "$DISK")
fi
# ---- keep /home: an earlier install by this script on this disk = partitions named boot, root, home (with the right
# types) directly after each other. Anything else, or more than one of them, isn't offered.
old_boot="" old_root="" old_home="" old_found=0
umount -R "$MNT" 2>/dev/null || true; for m in home root old-home old-root; do cryptsetup close "$m" 2>/dev/null || true; done   # an earlier run
p2="" k2="" p1="" k1=""
while read -r p k; do
    if [[ $k == 933ac7e1-2eb4-4f13-b844-0e14e2aef915/home && $k1 == 4f68bce3-e8cd-4db1-96e7-fbcaf984b709/root \
          && ( $k2 == "$ESP_GUID/EFI" || ( $k2 == bc13c2ff-59e6-4262-a352-b275fd6f7172/arch-boot && -n $existing_esp ) ) ]]; then
        old_found=$((old_found + 1))
        case "$(blkid -o value -s TYPE "$p" 2>/dev/null)/$(blkid -o value -s LABEL "$p" 2>/dev/null)" in
            ext4/home|crypto_LUKS/home-crypt)
                (( $(blockdev --getsize64 "$p1") >= 20 * 1024**3 && $(blockdev --getsize64 "$p2") >= 900 * 1024**2 )) \
                    && old_boot=$p2 old_root=$p1 old_home=$p ;;
        esac
    fi
    p2=$p1 k2=$k1 p1=$p k1=$k
done < <(lsblk -lnpo START,NAME,PARTTYPE,PARTLABEL "$DISK" 2>/dev/null | awk '$1 ~ /^[0-9]+$/ {print $1, $2, tolower($3) "/" $4}' | sort -n | cut -d' ' -f2-)
(( old_found == 1 )) || old_home=""

if [[ -z ${INSTALL_MODE:-} ]]; then
    INSTALL_MODE=wipe
    if [[ $(lsblk -lno TYPE "$DISK" | grep -c part) -gt 0 && ${ASSUME_YES:-no} != yes ]]; then
        printf '\n  %sThis disk is not empty.%s On %s now:\n\n' "$c_warn" "$c_off" "$DISK"
        while read -r p size fs; do
            printf '    %-16s %8s  %s\n' "${p#/dev/}" "$size" "$(part_os "$p" "$fs")"
        done < <(lsblk -lnpo NAME,SIZE,FSTYPE,TYPE "$DISK" | awk '$NF=="part" {print $1, $2, (NF>3 ? $3 : "")}')
        printf '    %-16s %8s  (largest block; 30 GiB needed to install next to the rest)\n\n' "unallocated" "${free_gib}G"
        choices=1
        printf '    1) Erase the whole disk: %severything listed above is deleted%s, other systems included\n' "$c_warn" "$c_off"
        if (( free_gib >= 30 )); then
            choices=12
            printf '    2) Keep all of it, and install into the %s GiB of unallocated space\n' "$free_gib"
        elif [[ -n $SHRINK_PART ]]; then
            choices=12
            printf '    2) Keep all of it: shrink %s to make room, and install next to it (you pick how much)\n' "${SHRINK_PART#/dev/}"
        fi
        if [[ -n $old_home ]]; then
            choices+=3
            printf '    3) Install Arch again and keep your files: only the system (%s) is erased, /home (%s) stays\n' "${old_root#/dev/}" "${old_home#/dev/}"
        fi
        printf '    q) Stop here, change nothing\n\n'
        pick="${choices:0:1}$(sed 's/./, &/g' <<<"${choices:1}") or q"
        if [[ $choices != *2* && -z $old_home ]]; then
            printf '  Want to keep a system that is on it? Then stop here and make 30+ GiB of unallocated space first:\n'
            if [[ $hibernated == yes ]]; then
                printf '  - The Linux on it is hibernated: start it and shut it down properly, then come back.\n'
            fi
            printf '  - Windows: in Windows, Disk Management -> right-click C: -> Shrink Volume.\n'
            printf '  - Linux that is encrypted, on LVM or btrfs, or too full: with GParted from a live USB.\n'
            printf '  - A disk with an old MBR partition table (made for BIOS, not UEFI) can only be erased.\n\n'
        fi
        ask_until mode_n "Which one? $pick" "" '[[ $REPLY == q || ( $REPLY =~ ^[123]$ && $choices == *$REPLY* ) ]]' "type $pick"
        case $mode_n in
            q) die "stopped, nothing was changed." ;;
            2) (( free_gib >= 30 )) && INSTALL_MODE=free || INSTALL_MODE=shrink ;;
            3) INSTALL_MODE=home ;;
        esac
    fi
fi
case $INSTALL_MODE in
    wipe) SHRINK_PART="" ;;
    free) SHRINK_PART=""
          (( free_gib >= 30 )) || die "INSTALL_MODE=free needs 30+ GiB of unallocated space on $DISK (largest free block: ${free_gib} GiB). Shrink a partition first (Windows: Disk Management -> Shrink Volume; Linux on ext4: INSTALL_MODE=shrink)." ;;
    shrink) # = free, after making the room: SHRINK_GIB from the ext4 partition with the most unused space
          [[ -n $SHRINK_PART ]] || die "INSTALL_MODE=shrink: no ext4 partition on $DISK that can give 30+ GiB (or there is enough unallocated space already: use free)."
          def_shrink=$(( shrink_max / 2 )); (( def_shrink < 30 )) && def_shrink=30
          part_gib=$(( $(blockdev --getsize64 "$SHRINK_PART") / 1024**3 ))
          echo; info "$SHRINK_PART is ${part_gib} GiB and can give up to ${shrink_max} GiB."
          ask_until SHRINK_GIB "How many GiB for Arch?" "$def_shrink" '[[ $REPLY =~ ^[0-9]+$ ]] && (( REPLY >= 30 && REPLY <= shrink_max ))' \
              "enter a number of GiB from 30 to ${shrink_max}"
          INSTALL_MODE=free free_gib=$SHRINK_GIB ;;
    home) [[ -n $old_home ]] || die "INSTALL_MODE=home: no earlier install by this installer on $DISK (or more than one), nothing was changed."
          SHRINK_PART="" ;;
    *)    die "INSTALL_MODE must be wipe, free, shrink or home (got: $INSTALL_MODE)" ;;
esac
KEEP_HOME=no
if [[ $INSTALL_MODE == home ]]; then
    KEEP_HOME=yes
    # shellcheck source=/dev/null
    source "$SCRIPT_DIR/keep-home.sh"
    keep_home_look          # opens the old partitions read-only; sets INSTALL_MODE (wipe | free) for the boot files
fi
if [[ $INSTALL_MODE == free && $KEEP_HOME == no ]]; then
    printf '\n  %sInstalling next to another system: please read%s\n\n' "${c_warn:-}" "${c_off:-}"
    if [[ -n $SHRINK_PART ]]; then
        cat <<EOF
  - Back up anything important first. $SHRINK_PART is made ${SHRINK_GIB} GiB smaller; its files stay, but
    ${c_warn}a power cut while it shrinks can destroy them${c_off}. Laptop or tablet: plug in the charger.
    It is checked for errors before and after. The other partitions are not touched.
EOF
    else
        cat <<'EOF'
  - Back up anything important first. This installer only uses space that is already
    unallocated and never resizes, moves or formats existing partitions, but a mistake or a
    power cut while partitioning can still cost data.
EOF
    fi
    if [[ $win_here == yes ]]; then
        cat <<EOF
  - Windows: Disk Management -> right-click C: -> Shrink Volume.
  - Windows + BitLocker: get your BitLocker recovery key BEFORE continuing
    (https://account.microsoft.com/devices/recoverykey, or in Windows: manage-bde -protectors -get C:).
    Turning Secure Boot off or changing the boot order can make Windows ask for it at its next
    start; without the key you are locked out of Windows.$( [[ -n $bitlocker ]] && printf '\n    BitLocker IS ON for: %s' "$bitlocker" )
  - Turn off Windows' Fast Startup (Control Panel -> Power Options -> Choose what the power
    buttons do). With it on, Windows never fully shuts down and its drive can't be used safely
    from Linux.
  - Windows updates sometimes make Windows start first again; fix that in the PC's BIOS boot
    order (pick "Linux Boot Manager").
  - Clock: Windows keeps the hardware clock in local time; Arch will be set the same way, so
    the time is right in both.
EOF
    fi
    if [[ $linux_here == yes ]]; then
        cat <<'EOF'
  - The other Linux: its boot loader (GRUB, systemd-boot, ...) stays as it is and gets an entry in the new menu.
EOF
    fi
    cat <<'EOF'
  - Boot menu: at every start you pick Arch or the other system (Arch is the default). If the
    PC ever starts the other system directly, pick "Linux Boot Manager" in its boot menu
    (often F12 / F11 / Esc at power-on).

EOF
    if [[ $mode_preset != yes ]]; then
        ask_yn free_ok "Continue with the free-space install? y/n" "n"
        [[ $free_ok == yes ]] || die "aborted, nothing was changed."
    fi
    # boot partition: a 1 GiB XBOOTLDR next to an existing (often small) EFI partition, else a new EFI one
    [[ -n $existing_esp ]] && boot_kind=xbootldr || boot_kind=esp
fi
if [[ $KEEP_HOME == yes ]]; then
    # the partitions stay exactly as they are; only the swap file's share of root can be chosen
    root_gib=$(( $(blockdev --getsize64 "$old_root") / 1024**3 ))
    def_swap=$(( root_gib / 8 )); (( def_swap > 8 )) && def_swap=8; max_swap=$(( root_gib - 20 )); (( def_swap > max_swap )) && def_swap=$max_swap
    ask_until SWAP_SIZE "Size of swap in GiB (a file inside root, ${root_gib} GiB)" "$def_swap" '[[ $REPLY =~ ^[0-9]+$ ]] && (( REPLY <= max_swap ))' \
        "enter a number of GiB from 0 (none) to ${max_swap}"
    SWAP_SIZE=$(( 10#$SWAP_SIZE )) ROOT_SIZE=$(( root_gib - SWAP_SIZE )) HOME_SIZE=rest
    left=$(( $(blockdev --getsize64 "$old_home") / 1024**3 ))
else
space_gib=$disk_gib; where="$DISK (${disk_gib} GiB)"
[[ $INSTALL_MODE == free ]] && { space_gib=$free_gib; where="the free space on $DISK (${free_gib} GiB)"; }
cat <<EOF

  How ${where} will be split:

    [ boot 1 GiB ][ root  /           ][ home  /home              ]
                    Arch + programs      your files: documents,
                    + settings           downloads, games, ...

  root : a full install uses ~12 GiB; the default leaves room for more programs. About 0.4 GiB of it is
         the spare kernel (LTS), which you can pick in the boot menu if an update breaks the normal one.
  swap : a file inside root (added to its size), for when memory runs out.
  home : press Enter to give it everything that is left.
  Separate, so a full /home can't stop the system, and Arch can be installed again later without
  losing your files (this installer offers that when it finds an earlier install).

EOF
def_root=64; (( space_gib < 160 )) && def_root=$(( space_gib * 3 / 5 )); (( def_root < 24 )) && def_root=24
ask_until ROOT_SIZE "Size of root (/) in GiB" "$def_root" \
    '[[ $REPLY =~ ^[0-9]+$ ]] && (( REPLY >= 20 && REPLY + 1 + 8 <= space_gib ))' \
    "enter a number of GiB: at least 20 (24+ recommended for updates), and leave at least 8 GiB for /home"
# Swap on disk, as a file in / (so it is encrypted with it). zram (compressed memory) is always there and used first.
max_swap=$(( space_gib - 1 - ROOT_SIZE - 8 )); (( max_swap > 64 )) && max_swap=64
ram_gib=$(( ($(awk '/^MemTotal/ {print $2}' /proc/meminfo) + 1048575) / 1048576 ))
def_swap=4; (( ram_gib <= 16 )) && def_swap=8
(( def_swap > space_gib / 10 )) && def_swap=$(( space_gib / 10 )); (( def_swap > max_swap )) && def_swap=$max_swap
if [[ -z ${SWAP_SIZE:-} && ${ASSUME_YES:-no} != yes ]]; then
    printf '\n  This PC has %s GB of memory. Compressed memory (zram) is always set up; swap on disk is the reserve after that:\n' "$ram_gib"
    printf '  without it, programs get closed when memory is full. 0 = none. Not for hibernation (that is not set up).\n'
fi
ask_until SWAP_SIZE "Size of swap in GiB" "$def_swap" '[[ $REPLY =~ ^[0-9]+$ ]] && (( REPLY <= max_swap ))' \
    "enter a number of GiB from 0 (none) to ${max_swap}"
SWAP_SIZE=$(( 10#$SWAP_SIZE ))
left=$(( space_gib - 1 - ROOT_SIZE - SWAP_SIZE ))
info "root = ${ROOT_SIZE} GiB$( (( SWAP_SIZE )) && echo " + ${SWAP_SIZE} GiB swap" || true), ${left} GiB left for /home"
ask_until HOME_SIZE "Size of /home in GiB (Enter = all ${left} GiB)" "rest" \
    '[[ $REPLY == rest ]] || { [[ $REPLY =~ ^[0-9]+$ ]] && (( REPLY >= 8 && REPLY <= left )); }' \
    "press Enter for all ${left} GiB, or enter a number between 8 and ${left}"
if [[ $HOME_SIZE == rest ]]; then info "home = ${left} GiB (all that is left)"
else info "home = ${HOME_SIZE} GiB, $(( left - HOME_SIZE )) GiB stays unallocated for later"; fi
fi
# Snapshots need Btrfs for /; without them it is ext4. /home is ext4 either way.
if [[ -z ${SNAPSHOTS:-} && ${ASSUME_YES:-no} != yes ]]; then
    printf '\n  Snapshots: before every update the system saves its state. If an update breaks something, pick "Go back to an\n'
    printf '  earlier state" in the boot menu. They take some room in root and never touch /home (so they are no backup of your files).\n'
fi
ask_yn SNAPSHOTS "Use snapshots? y/n" "y"

ask HOST_NAME "Hostname" "${old_host:-archlinux}"
[[ $KEEP_HOME == yes ]] && keep_home_user
ask_until USERNAME "Username" "" '[[ $REPLY =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]' "lowercase letters, digits, - and _ (start with a letter)"
ask_password USER_PASSWORD "Password for $USERNAME (also used for sudo)"
ask_until TIMEZONE "Timezone (Region/City)" "America/New_York" '[[ -f /usr/share/zoneinfo/$REPLY && $REPLY != */ ]]' \
    "unknown timezone (examples: Europe/Berlin, America/Chicago, Asia/Tokyo)"
ask LOCALE "Locale" "en_US.UTF-8"
ask KEYMAP "Console keymap" "us"
# Desktop session(s): same bar, keys and colors in both. DESKTOPS=both | niri | umbriel (answers file).
if [[ -z ${DESKTOPS:-} && ${ASSUME_YES:-no} != yes ]]; then
    cat <<'EOF'

  Which desktop? Same bar, keys, colors and lock screen in both; with both you pick one on the
  login screen (bottom left).

    1) Both
    2) niri     scrolling columns of windows; the most tested here
    3) Umbriel  scrolling too, plus other layouts, scratchpads and HDR; newer

EOF
    ask_until desk_n "1, 2 or 3" "1" '[[ $REPLY =~ ^[123]$ ]]' "type 1, 2 or 3"
    case $desk_n in 1) DESKTOPS=both ;; 2) DESKTOPS=niri ;; 3) DESKTOPS=umbriel ;; esac
fi
DESKTOPS=${DESKTOPS:-both}; DESKTOPS=${DESKTOPS,,}
case $DESKTOPS in
    both)    desk_lists=("$PKG_DIR/desktop-niri.txt" "$PKG_DIR/desktop-umbriel.txt"); desk_txt="niri + Umbriel" ;;
    niri)    desk_lists=("$PKG_DIR/desktop-niri.txt"); desk_txt=niri ;;
    umbriel) desk_lists=("$PKG_DIR/desktop-umbriel.txt"); desk_txt=Umbriel ;;
    *)       die "DESKTOPS must be both, niri or umbriel (got: $DESKTOPS)" ;;
esac
# Optional apps, by group. APPS=all | none | id,id,... (answers file); INSTALL_APPS=yes/no still works.
mapfile -t app_list < <(app_groups)
all_ids=$(printf '%s\n' "${app_list[@]}" | cut -d'|' -f1 | paste -sd,)
if [[ -z ${APPS:-} && -n ${INSTALL_APPS:-} ]]; then
    case ${INSTALL_APPS,,} in y|yes) APPS=all ;; *) APPS=none ;; esac
fi
if [[ -z ${APPS:-} && ${ASSUME_YES:-no} == yes ]]; then APPS=all; fi
if [[ -z ${APPS:-} ]]; then
    echo; info "Optional apps"
    n=0
    for g in "${app_list[@]}"; do
        d=${g#*|}; n=$((n + 1))
        title=${d%% (*}; items=""; [[ $d == *" ("* ]] && items=${d#* (} && items=${items%)}
        printf '   %2d  %-20s %s%s%s\n' "$n" "$title" "$c_dim" "$items" "$c_off"
    done
    ask_until apps_pick "Enter = all, n = none, or the numbers you want (e.g. 1 6 10)" "all" \
        '[[ ${REPLY,,} =~ ^(all|a|n|none)$ || $REPLY =~ ^[0-9\ ,]+$ ]]' "type the numbers, n, or press Enter for all"
    case ${apps_pick,,} in
        all|a) APPS=all ;;
        n|none) APPS=none ;;
        *) picked=()
           for i in ${apps_pick//,/ }; do
               (( i >= 1 && i <= ${#app_list[@]} )) || { warn "no app group $i, skipped"; continue; }
               g=${app_list[i - 1]}; picked+=("${g%%|*}")
           done
           APPS=$(IFS=,; echo "${picked[*]}"); [[ -z $APPS ]] && APPS=none ;;
    esac
fi
case ${APPS,,} in
    all)  IFS=, read -ra app_sel <<< "$all_ids" ;;
    none) app_sel=() ;;
    *)    IFS=, read -ra app_sel <<< "${APPS// /}"
          ids=(); for id in "${app_sel[@]}"; do
              # media (VLC, feh) is always installed since 2026-12-05: old answers files may still name it
              [[ $id == media ]] && continue
              [[ ",$all_ids," == *",$id,"* ]] || die "unknown app group '$id' in APPS (known: $all_ids)"
              ids+=("$id")
          done; app_sel=("${ids[@]}") ;;
esac
[[ ${#app_sel[@]} -gt 0 ]] && INSTALL_APPS=yes || INSTALL_APPS=no
apps_txt=$( [[ ${APPS,,} == all || ${APPS,,} == none ]] && echo "${APPS,,}" || (IFS=,; echo "${app_sel[*]}") )

# Disk encryption (LUKS2 on / and /home). / asks for the disk password; /home unlocks with a key file kept inside the
# encrypted /. A recovery key is generated and shown at the end. The TPM can type the password for you, but that only
# protects a stolen PC while Secure Boot is on (without it the TPM hands the key to any system started on this PC). So:
#   SECURE_BOOT=yes   password until Secure Boot is turned on in the BIOS, from then on the TPM (system/usr/local/bin/secure-boot)
#   TPM_UNLOCK=yes    TPM right away, without Secure Boot: convenient, weak
if [[ -z ${ENCRYPT:-} && ${ASSUME_YES:-no} != yes && $KEEP_HOME == no ]]; then
    printf '\n  Disk encryption keeps your files unreadable if the PC or its disk is stolen. You type a disk password at every\n'
    printf '  start. %sWithout a password it is only safe with Secure Boot on%s (next question).\n' "$c_warn" "$c_off"
fi
[[ $KEEP_HOME == yes ]] && ENCRYPT=$old_encrypted     # / and /home are always both encrypted or both not
ask_yn ENCRYPT "Encrypt the disk? y/n" "n"
has_tpm=no; [[ -e /sys/class/tpm/tpm0 ]] && has_tpm=yes
if [[ $ENCRYPT == yes ]]; then
    if [[ -z ${LUKS_PASSWORD:-} ]]; then
        ask_yn LUKS_SAME "Use your login password as the disk password? y/n" "y"
        if [[ $LUKS_SAME == yes ]]; then LUKS_PASSWORD=$USER_PASSWORD
        else ask_password LUKS_PASSWORD "Disk password"; fi
    fi
fi
if [[ -z ${SECURE_BOOT:-} && ${ASSUME_YES:-no} != yes ]]; then
    printf '\n  Secure Boot is off now (this USB stick needs that). The new system can be made ready for it: turn it on in the\n'
    printf '  BIOS afterwards, or leave it off, both work. The first start then shows a blue screen once, to approve this\n'
    printf "  PC's own key; the steps are shown at the end. It needs a keyboard.\n"
fi
ask_yn SECURE_BOOT "Get it ready for Secure Boot? y/n" "$([[ $ENCRYPT == yes ]] && echo y || echo n)"
# unlock = password | secureboot (password until Secure Boot is on, then the TPM) | tpm (right away)
unlock=password enc_txt=no
if [[ $ENCRYPT == yes ]]; then
    if [[ $has_tpm == no ]]; then enc_txt="yes, password at every start (no TPM found)"
    elif [[ $SECURE_BOOT == yes ]]; then
        unlock=secureboot; enc_txt="yes, password at every start until Secure Boot is on, then by itself (TPM)"
    else
        if [[ -z ${TPM_UNLOCK:-} && ${ASSUME_YES:-no} != yes ]]; then
            printf '\n  This PC can unlock the disk by itself (TPM). %sWithout Secure Boot, someone who steals the whole PC can then\n' "$c_warn"
            printf '  get at your files%s; it only protects a disk that is taken out. "n" = type the password at every start.\n' "$c_off"
        fi
        ask_yn TPM_UNLOCK "Unlock without a password anyway? y/n" "n"
        [[ $TPM_UNLOCK == yes ]] && unlock=tpm
        [[ $unlock == tpm ]] && enc_txt="yes, unlocks by itself (TPM; weak without Secure Boot)" || enc_txt="yes, password at every start"
    fi
fi

# Reaching this PC while nobody is at it (asked with the remote / streaming groups; SSH / AUTOLOGIN /
# WOL=yes in an answers file also work without them). All off unless chosen.
wired_nics() {  # "name mac" of each wired network card (real hardware or a VM's, no Wi-Fi, no bridges)
    local d n
    for d in /sys/class/net/*; do
        n=${d##*/}
        if [[ -e $d/device && ! -e $d/wireless && ! -e $d/phy80211 && $(cat "$d/type") == 1 ]]; then
            echo "$n $(cat "$d/address")"
        fi
    done
}
nics=$(wired_nics)
if has_app remote && [[ -z ${SSH:-} && ${ASSUME_YES:-no} != yes ]]; then
    cat <<'EOF'

  SSH logins: open a terminal on this PC from your other devices. Anyone on the same network can
  then try your username and password, so only turn it on with a strong password. The firewall
  lets SSH through on every network; "firewall.sh ssh home" limits it to home later.

EOF
fi
if has_app remote; then ask_yn SSH "Allow SSH logins? y/n" "n"; else SSH=${SSH:-no}; ask_yn SSH "" "n"; fi
if has_app streaming && [[ -z ${WOL:-} && ${ASSUME_YES:-no} != yes ]]; then
    cat <<'EOF'

  Wake-on-LAN: turn this PC on from another device, e.g. with Moonlight's "Wake PC".
  Needs a network cable (not Wi-Fi), and usually a setting in the PC's BIOS too. The wake signal
  only works inside your home network; from elsewhere, a device at home that is on has to send it.

EOF
fi
if has_app streaming; then ask_yn WOL "Turn on Wake-on-LAN? y/n" "n"; else WOL=${WOL:-no}; ask_yn WOL "" "n"; fi
if [[ $WOL == yes && -z $nics ]]; then
    warn "No wired network card found now; Wake-on-LAN will apply if one is added later."
fi
# AUTOLOGIN = no | ondemand (system/usr/local/bin/remote-login, over SSH) | yes
if has_app streaming && [[ -z ${AUTOLOGIN:-} && ${ASSUME_YES:-no} != yes ]]; then
    cat <<EOF

  Reaching this PC after a (re)start: Sunshine only runs once you are logged in, so Moonlight can't
  connect while the PC waits at its login screen.
    1) Nothing special: log in at the PC first
    2) Log in from another device when you want to: over SSH, one command logs you in with the
       screen locked, then Moonlight connects and you type your password there. Turns SSH logins
       on (use a strong password).
    3) Always log in by itself at startup, then show the lock screen. ${c_warn}Less safe:${c_off} your account is
       open behind the lock screen after every start, and for a moment the screen isn't locked yet.
       Not for laptops or PCs that people you don't trust can get to.

EOF
    ask_until LOGIN_N "Which one? 1/2/3" "1" '[[ $REPLY =~ ^[123]$ ]]' "type 1, 2 or 3"
    case $LOGIN_N in 2) AUTOLOGIN=ondemand; SSH=yes ;; 3) AUTOLOGIN=yes ;; *) AUTOLOGIN=no ;; esac
fi
AUTOLOGIN=${AUTOLOGIN:-no}; AUTOLOGIN=${AUTOLOGIN,,}
case $AUTOLOGIN in
    y|yes) AUTOLOGIN=yes ;; n|no) AUTOLOGIN=no ;;
    ondemand) [[ $SSH == yes ]] || die "AUTOLOGIN=ondemand needs SSH=yes (it is started over SSH)." ;;
    *) die "AUTOLOGIN must be no, ondemand or yes (got: $AUTOLOGIN)" ;;
esac
login_txt=$AUTOLOGIN; [[ $AUTOLOGIN == ondemand ]] && login_txt="on request over SSH"
until_sb=""; [[ $unlock == secureboot ]] && until_sb=" until Secure Boot is on"
if [[ $AUTOLOGIN == ondemand && $ENCRYPT == yes && $unlock != tpm ]]; then
    warn "The PC waits for the disk password at every start$until_sb, before SSH is up. Someone has to type it at the PC."
fi
if [[ $AUTOLOGIN == yes && $ENCRYPT == yes ]]; then
    if [[ $unlock == tpm ]]; then
        warn "The TPM unlocks the disk by itself, so with automatic login only the lock screen protects your files."
    else
        warn "The PC waits for the disk password at every start$until_sb, before the network is up."
        warn "Waking it remotely won't get you to the desktop unless someone types that password."
    fi
fi

home_txt="${HOME_SIZE} GiB"; free_txt=""
if [[ $HOME_SIZE == rest ]]; then home_txt="${left} GiB (all that is left)"
else free_txt="  (${left} - ${HOME_SIZE} = $(( left - HOME_SIZE )) GiB left unallocated)"; fi
if [[ $INSTALL_MODE == free ]]; then
    disk_txt="$DISK (${disk_gib} GiB): existing partitions KEPT, using ${free_gib} GiB of free space"
    [[ -n $SHRINK_PART ]] && disk_txt="$DISK (${disk_gib} GiB): existing systems KEPT, $SHRINK_PART shrinks by ${SHRINK_GIB} GiB"
    [[ $boot_kind == xbootldr ]] && boot_txt="boot 1 GiB (+ existing EFI $existing_esp)" || boot_txt="EFI 1 GiB"
else
    disk_txt="$DISK (${disk_gib} GiB) -- WILL BE ERASED"; boot_txt="EFI 1 GiB"
fi
if [[ $KEEP_HOME == yes ]]; then
    disk_txt="$DISK: $old_root (the old system) WILL BE ERASED, /home on $old_home is KEPT"
    boot_txt="boot $old_boot" home_txt="as it is, ${left} GiB"
fi
cat <<EOF

  Disk      : $disk_txt
              $boot_txt | / ${ROOT_SIZE} GiB$( (( SWAP_SIZE )) && echo " + ${SWAP_SIZE} GiB swap file" || echo ", no swap file") | /home ${home_txt}${free_txt}
  Hostname  : $HOST_NAME
  User      : $USERNAME
  Timezone  : $TIMEZONE   Locale: $LOCALE   Keymap: $KEYMAP
  Desktop   : ${desk_txt}
  Apps      : ${apps_txt}     Offline: $OFFLINE
  Encrypt   : ${enc_txt}
  Snapshots : ${SNAPSHOTS}
  Secure Boot: $([[ $SECURE_BOOT == yes ]] && echo "ready for it (off or on, your choice)" || echo "not prepared, leave it off")
  Remote    : SSH: ${SSH}, automatic login: ${login_txt}, Wake-on-LAN: ${WOL}
  Dotfiles  : $DOTFILES_REPO

EOF
if [[ "${ASSUME_YES:-no}" != yes ]]; then
    if [[ $KEEP_HOME == yes ]]; then
        read -rp "Type the disk name ($(basename "$DISK")) to erase the old system on $old_root and install again: " confirm </dev/tty
    elif [[ $INSTALL_MODE == free ]]; then
        read -rp "Type the disk name ($(basename "$DISK")) to install into its free space: " confirm </dev/tty
    else
        read -rp "Type the disk name ($(basename "$DISK")) to erase it and install: " confirm </dev/tty
    fi
    [[ "$confirm" == "$(basename "$DISK")" ]] || die "aborted, nothing was changed."
fi

# ---------------------------------------------------------------- hardware detection
ucode=()
grep -q GenuineIntel /proc/cpuinfo && ucode=(intel-ucode)
grep -q AuthenticAMD /proc/cpuinfo && ucode=(amd-ucode)

gpu=(mesa lib32-mesa)
gpus=$(lspci -nn | grep -E '\[03(00|02|80)\]' || true)
grep -q '\[1002:' <<<"$gpus" && gpu+=(vulkan-radeon lib32-vulkan-radeon)
grep -q '\[8086:' <<<"$gpus" && gpu+=(vulkan-intel lib32-vulkan-intel intel-media-driver)
nvidia=no
if grep -q '\[10de:' <<<"$gpus"; then
    # nvidia-open supports Turing (GTX 16 / RTX 20) and newer, i.e. PCI device IDs from 0x1e00 up.
    nv_old=no
    for id in $(grep -o '\[10de:[0-9a-fA-F]\{4\}\]' <<<"$gpus" | cut -c7-10); do (( 16#$id < 16#1e00 )) && nv_old=yes; done
    if [[ $nv_old == yes ]]; then
        warn "This NVIDIA GPU is older than Turing (GTX 16 / RTX 20); nvidia-open does not support it."
        warn "Installing with the open-source nouveau driver. For the proprietary one, after first boot: yay -S nvidia-580xx-dkms"
    else
        nvidia=yes
        gpu+=(nvidia-open-dkms nvidia-utils lib32-nvidia-utils libva-nvidia-driver)
    fi
fi
# VMs: virtio-gpu gives OpenGL (virgl) but no usable Vulkan, so use lavapipe (CPU Vulkan).
# Needed by Vulkan apps like skwd-wall, and gives Steam its 32-bit Vulkan driver
# (otherwise pacman picks lib32-nvidia-utils as the first provider).
grep -q -E '\[(1af4|1b36|1234|15ad):' <<<"$gpus" && gpu+=(vulkan-swrast lib32-vulkan-swrast)
vm_pkgs=()
case "$(systemd-detect-virt 2>/dev/null || true)" in
    kvm|qemu) vm_pkgs=(qemu-guest-agent spice-vdagent) ;;
    oracle)   vm_pkgs=(virtualbox-guest-utils) ;;
    vmware)   vm_pkgs=(open-vm-tools) ;;
esac
# Firmware Arch's linux-firmware bundle leaves out (the live ISO has it, the installed system wouldn't):
# Marvell Wi-Fi/Bluetooth (Surface Pro 2-6 and others: mwifiex), detected by loaded driver or PCI vendor 11ab.
fw=()
if lsmod | grep -qE '^(mwifiex|mwl8k|libertas|btmrvl|mwlwifi)' || lspci -nn | grep -q '\[11ab:'; then
    fw+=(linux-firmware-marvell)
fi
# Fingerprint reader that libfprint supports: systemd ships the list of USB ids. The lock screen takes
# fingerprints as soon as fprintd is there and a finger is enrolled.
fp=()
fp_list=/usr/lib/udev/hwdb.d/60-autosuspend-fingerprint-reader.hwdb
if [[ -f $fp_list ]]; then
    for d in /sys/bus/usb/devices/*/idVendor; do
        [[ -e $d ]] || continue
        id="usb:v$(cat "$d")p$(cat "${d%/*}/idProduct")"
        if grep -q -i -F "$id" "$fp_list"; then fp=(fprintd); break; fi
    done
fi
info "CPU microcode: ${ucode[*]:-none}. GPU packages: ${gpu[*]}. VM tools: ${vm_pkgs[*]:-none}. Extra firmware: ${fw[*]:-none}. Fingerprint: ${fp[*]:-no supported reader}"

# ---------------------------------------------------------------- partition + format
info "Partitioning $DISK"
umount -R "$MNT" 2>/dev/null || true
cryptsetup close home 2>/dev/null || true; cryptsetup close root 2>/dev/null || true   # from an earlier run
swapoff -a || true
home_end=0; [[ $HOME_SIZE != rest ]] && home_end="+${HOME_SIZE}G"
BOOT_MNT=/boot   # where the EFI partition is mounted (/efi next to an XBOOTLDR /boot)
if [[ $KEEP_HOME == yes ]]; then
    keep_home_partitions          # P_EFI, P_BOOT, P_ROOT, P_HOME, BOOT_MNT; /home is write-protected from here on
elif [[ $INSTALL_MODE == free ]]; then
    if [[ -n $SHRINK_PART ]]; then
        info "Making room: $SHRINK_PART gets ${SHRINK_GIB} GiB smaller. Don't turn the PC off."
        findmnt -rn -S "$SHRINK_PART" >/dev/null && die "$SHRINK_PART is mounted; unmount it first."
        ss=$(blockdev --getss "$DISK"); num=$(cat "/sys/class/block/${SHRINK_PART##*/}/partition")
        start=$(sgdisk -i "$num" "$DISK" | sed -n 's/^First sector: \([0-9]*\).*/\1/p')
        mib=$(( 1024**2 / ss ))
        # new end on a whole MiB, so the new partitions start aligned
        end=$(( (start + ($(blockdev --getsize64 "$SHRINK_PART") - SHRINK_GIB * 1024**3) / ss) / mib * mib ))
        [[ $start =~ ^[0-9]+$ ]] && (( end > start )) || die "can't read the partition table of $DISK (nothing was changed)."
        rc=0; e2fsck -f -p "$SHRINK_PART" || rc=$?
        (( rc <= 1 )) || die "$SHRINK_PART has errors that need a look first: start that system, or run 'e2fsck -f $SHRINK_PART' here. Its size was not changed."
        # filesystem first (a bit smaller than needed), then the partition, then let it fill the partition exactly
        resize2fs -p "$SHRINK_PART" "$(( (end - start) * ss / 1024 - 65536 ))K" || die "$SHRINK_PART could not be shrunk. The partitions were not changed."
        sfdisk -q --no-reread --no-tell-kernel -N "$num" "$DISK" <<<"$start, $(( end - start ))" || die "changing the partition table failed; $SHRINK_PART still has its old size there and works."
        partprobe "$DISK"; udevadm settle
        [[ $(blockdev --getsize64 "$SHRINK_PART") == $(( (end - start) * ss )) ]] || die "the new size of $SHRINK_PART was not picked up. Restart the PC and run the installer again."
        resize2fs "$SHRINK_PART"
        e2fsck -f -n "$SHRINK_PART" >/dev/null || die "$SHRINK_PART reports errors after shrinking. Stopped before adding anything."
        free_s=$(sgdisk -F "$DISK" 2>/dev/null | tail -1) free_e=$(sgdisk -E "$DISK" 2>/dev/null | tail -1)
        (( (free_e - free_s + 1) * ss >= SHRINK_GIB * 1024**3 )) || die "not enough free space after shrinking."
    fi
    # Only new partitions, placed one after another inside the largest free block found above
    # (explicit sectors: sgdisk's default "largest block" could jump to another gap).
    for p in $(lsblk -lnpo NAME,TYPE "$DISK" | awk '$2=="part"{print $1}'); do
        findmnt -rn -S "$p" >/dev/null && die "$p is mounted; unmount it first."
    done
    nextnum() { local n=1; while sgdisk -i "$n" "$DISK" 2>/dev/null | grep -q '^Partition GUID code'; do n=$((n+1)); done; echo $n; }
    lastsec() { sgdisk -i "$1" "$DISK" | sed -n 's/^Last sector: \([0-9]*\).*/\1/p'; }
    newpart() {  # newpart START END(+NG or sector) TYPE LABEL -> partition number
        local n; n=$(nextnum)
        sgdisk -n "$n:$1:$2" -t "$n:$3" -c "$n:$4" "$DISK" >/dev/null || die "creating partition $n failed (nothing else was changed)"
        echo "$n"
    }
    if [[ $boot_kind == xbootldr ]]; then n_boot=$(newpart "$free_s" +1G ea00 arch-boot)
    else n_boot=$(newpart "$free_s" +1G ef00 EFI); fi
    n_root=$(newpart $(( $(lastsec "$n_boot") + 1 )) +"$(( ROOT_SIZE + SWAP_SIZE ))"G 8304 root)
    [[ $home_end == 0 ]] && home_end=$free_e
    n_home=$(newpart $(( $(lastsec "$n_root") + 1 )) "$home_end" 8302 home)
    partprobe "$DISK"; udevadm settle
    P_BOOT=$(part "$n_boot") P_ROOT=$(part "$n_root") P_HOME=$(part "$n_home")
    for p in "$P_BOOT" "$P_ROOT" "$P_HOME"; do wipefs -aq "$p"; done   # stale signatures in the old free space
    if [[ $boot_kind == xbootldr ]]; then
        P_EFI=$existing_esp BOOT_MNT=/efi
        mkfs.fat -F32 -n BOOT "$P_BOOT" >/dev/null
    else
        P_EFI=$P_BOOT
        mkfs.fat -F32 -n EFI "$P_EFI" >/dev/null
    fi
else
    wipefs -af "$DISK"
    sgdisk -Z "$DISK" >/dev/null
    sgdisk -n1:0:+1G -t1:ef00 -c1:EFI \
           -n2:0:+"$(( ROOT_SIZE + SWAP_SIZE ))"G -t2:8304 -c2:root \
           -n3:0:"$home_end" -t3:8302 -c3:home "$DISK" >/dev/null
    partprobe "$DISK"; udevadm settle
    P_EFI=$(part 1) P_ROOT=$(part 2) P_HOME=$(part 3)
    mkfs.fat -F32 -n EFI "$P_EFI" >/dev/null
fi
DEV_ROOT=$P_ROOT DEV_HOME=$P_HOME
if [[ $ENCRYPT == yes ]]; then
    info "Encrypting $([[ $KEEP_HOME == yes ]] && echo "/" || echo "/ and /home") (LUKS2)"
    if [[ $KEEP_HOME == no ]]; then      # a kept /home has its new key already (keep-home.sh)
        home_key=$(mktemp); chmod 600 "$home_key"
        head -c 64 /dev/urandom > "$home_key"
    fi
    printf '%s' "$LUKS_PASSWORD" | cryptsetup luksFormat --type luks2 --batch-mode --label root-crypt "$P_ROOT" --key-file=-
    printf '%s' "$LUKS_PASSWORD" | cryptsetup open --key-file=- "$P_ROOT" root
    if [[ $KEEP_HOME == no ]]; then
        cryptsetup luksFormat --type luks2 --batch-mode --label home-crypt "$P_HOME" --key-file="$home_key"
        # the password opens /home too (rescue from a live USB), besides the key file
        printf '%s' "$LUKS_PASSWORD" | cryptsetup luksAddKey --key-file="$home_key" "$P_HOME" -
        cryptsetup open --key-file="$home_key" "$P_HOME" home
    fi
    DEV_ROOT=/dev/mapper/root DEV_HOME=/dev/mapper/home
fi
[[ $KEEP_HOME == yes ]] || mkfs.ext4 -q -F -L home "$DEV_HOME"
if [[ $SNAPSHOTS == yes ]]; then
    # @ is /; what must not go back together with the system gets its own subvolume next to it: logs, package cache, the
    # swap file, Docker's and libvirt's data
    subvols=("@snapshots .snapshots 750" "@log var/log 755" "@cache var/cache 755" "@swap swap 700" "@docker var/lib/docker 710"
             "@containerd var/lib/containerd 711" "@vms var/lib/libvirt/images 711")
    btrfs_opts=noatime,compress=zstd:1
    mkfs.btrfs -q -f -L root "$DEV_ROOT"
    mount "$DEV_ROOT" "$MNT"
    btrfs subvolume create "$MNT/@" >/dev/null
    for v in "${subvols[@]}"; do read -r sv _ <<<"$v"; btrfs subvolume create "$MNT/$sv" >/dev/null; done
    chattr +C "$MNT/@vms" "$MNT/@swap"      # disk images: no copy-on-write
    umount "$MNT"
    mount -o "$btrfs_opts,subvol=@" "$DEV_ROOT" "$MNT"
    for v in "${subvols[@]}"; do
        read -r sv dir mode <<<"$v"
        mount --mkdir -o "$btrfs_opts,subvol=$sv" "$DEV_ROOT" "$MNT/$dir"; chmod "$mode" "$MNT/$dir"
    done
    mkdir -p "$MNT"/var/lib/{machines,portables}      # else systemd makes them subvolumes, which snapshots leave out
else
    mkfs.ext4 -q -F -L root "$DEV_ROOT"
    mount "$DEV_ROOT" "$MNT"
fi
mount --mkdir -o umask=0077 "$P_EFI" "$MNT$BOOT_MNT"
[[ $BOOT_MNT == /efi ]] && mount --mkdir -o umask=0077 "$P_BOOT" "$MNT/boot"
[[ $KEEP_HOME == yes ]] && keep_home_open       # checks that nothing about it changed, ends the write protection
mount --mkdir "$DEV_HOME" "$MNT/home"
[[ $KEEP_HOME == yes && -d $MNT/home/$USERNAME ]] && keep_home_save

# ---------------------------------------------------------------- packages
enable_multilib() { sed -i '/^#\[multilib\]/,/^#Include/ s/^#//' "$1"; }
sed -i 's/^#ParallelDownloads.*/ParallelDownloads = 5/' /etc/pacman.conf
enable_multilib /etc/pacman.conf

pkgs=( $(pkgs_from "$PKG_DIR/base.txt" "$PKG_DIR/desktop.txt" "${desk_lists[@]}") "${ucode[@]}" "${gpu[@]}" "${vm_pkgs[@]}" "${fw[@]}" "${fp[@]}" )
[[ $INSTALL_APPS == yes ]] && pkgs+=( $(group_pkgs "$PKG_DIR/apps.txt" "${app_sel[@]}") )
[[ $SNAPSHOTS == yes ]] && pkgs+=( $(pkgs_from "$PKG_DIR/snapshots.txt") )
aur_failed=()
aur=( $(pkgs_from "$PKG_DIR/desktop-aur.txt") )
[[ $INSTALL_APPS == yes ]] && aur+=( $(group_pkgs "$PKG_DIR/apps-aur.txt" "${app_sel[@]}") )

pacstrap_conf=/etc/pacman.conf
if [[ $OFFLINE == yes ]]; then
    # AUR packages are pre-built into the offline repo, so they install like any other.
    for p in "${aur[@]}"; do [[ $p == yay ]] && pkgs+=(yay-bin) || pkgs+=("$p"); done; aur=()
    pacstrap_conf=/tmp/pacman-offline.conf
    cat > "$pacstrap_conf" <<EOF
[options]
Architecture = auto
SigLevel = Required DatabaseOptional
LocalFileSigLevel = Optional
[offline]
SigLevel = Optional TrustAll
Server = file://$OFFLINE_REPO
EOF
else
    info "Refreshing keyring"
    pacman -Sy --noconfirm --needed archlinux-keyring
fi

# keymap before pacstrap: mkinitcpio runs during it and warns when vconsole.conf is missing
install -Dm644 /dev/stdin "$MNT/etc/vconsole.conf" <<<"KEYMAP=$KEYMAP"
# Sunshine's package loads these two modules when it is installed. That can't work before the new system has
# booted ("modprobe: FATAL", "command failed to execute correctly"), so skip them until the packages are in.
# Not in /etc/modprobe.d: mkinitcpio would copy the rule into the boot image.
skip_modules="$MNT/usr/local/lib/modprobe.d/arch-installer.conf"
install -Dm644 /dev/stdin "$skip_modules" <<<$'install uinput /bin/true\ninstall uhid /bin/true'
info "Installing ${#pkgs[@]} packages (pacstrap)"
pacstrap -K -C "$pacstrap_conf" "$MNT" "${pkgs[@]}"
genfstab -U "$MNT" >> "$MNT/etc/fstab"
# subvolumes by name only: after going back to a snapshot, @ is another subvolume with the same name
sed -i 's/,subvolid=[0-9]*//; s/subvolid=[0-9]*,//' "$MNT/etc/fstab"
if [[ $ENCRYPT == yes ]]; then
    # /home opens at boot with this key file (systemd-cryptsetup finds /etc/cryptsetup-keys.d/<name>.key)
    install -Dm400 "$home_key" "$MNT/etc/cryptsetup-keys.d/home.key"; shred -u "$home_key"
    chmod 700 "$MNT/etc/cryptsetup-keys.d"
    echo "home UUID=$(blkid -s UUID -o value "$P_HOME") none luks,discard" >> "$MNT/etc/crypttab"
fi

make_swap() {   # make_swap FILE MiB   (Btrfs wants it without copy-on-write and compression)
    if [[ $(stat -f -c %T "$(dirname "$1")") == btrfs ]]; then btrfs filesystem mkswapfile --size "${2}m" "$1" >/dev/null
    else ( umask 077; fallocate -l "${2}M" "$1" ) && chmod 600 "$1" && mkswap -q "$1"; fi
}
if (( SWAP_SIZE )); then     # lower priority than zram (100), so it is only used when that is full
    swap_file=/swapfile; [[ $SNAPSHOTS == yes ]] && swap_file=/swap/swapfile
    make_swap "$MNT$swap_file" $(( SWAP_SIZE * 1024 )) \
        && printf '\n# swap file (installer)\n%s none swap defaults,pri=10 0 0\n' "$swap_file" >> "$MNT/etc/fstab" \
        || { rm -f "$MNT$swap_file"; warn "couldn't make the swap file; the system works without it"; }
fi

# target keeps the normal online pacman.conf, with multilib + parallel downloads
sed -i 's/^#ParallelDownloads.*/ParallelDownloads = 5/' "$MNT/etc/pacman.conf"
sed -i -e 's/^#Color$/Color/' -e 's/^#VerbosePkgLists$/VerbosePkgLists/' "$MNT/etc/pacman.conf"
grep -q '^ILoveCandy' "$MNT/etc/pacman.conf" || sed -i '/^ParallelDownloads/a ILoveCandy' "$MNT/etc/pacman.conf"   # pac-man progress bar
enable_multilib "$MNT/etc/pacman.conf"

# ---------------------------------------------------------------- system config
info "Configuring system"
ln -sf "/usr/share/zoneinfo/$TIMEZONE" "$MNT/etc/localtime"
if [[ $INSTALL_MODE == wipe ]]; then
    # the check above ran before $DISK was erased: Windows that was on it is gone now, so only
    # Windows on another disk still counts (a Surface that came with Windows got a local-time
    # clock and booted 5 h off until NTP fixed it)
    windows=no
    lsblk -lnpo NAME,PKNAME,FSTYPE 2>/dev/null | awk -v d="$DISK" \
        '$1 != d && $2 != d && tolower($NF) ~ /^(ntfs|bitlocker)$/' | grep -q . && windows=yes
fi
if [[ $windows == yes ]]; then
    # Windows keeps the hardware clock in local time; match it, or one of them is hours off
    in_chroot "hwclock --systohc --localtime"
else
    in_chroot "hwclock --systohc"
fi
sed -i "s/^#\(${LOCALE//./\\.} \)/\1/" "$MNT/etc/locale.gen"
grep -q "^${LOCALE} " "$MNT/etc/locale.gen" || echo "$LOCALE UTF-8" >> "$MNT/etc/locale.gen"
in_chroot "locale-gen" >/dev/null
echo "LANG=$LOCALE" > "$MNT/etc/locale.conf"
echo "KEYMAP=$KEYMAP" > "$MNT/etc/vconsole.conf"
echo "$HOST_NAME" > "$MNT/etc/hostname"
cat > "$MNT/etc/hosts" <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOST_NAME.localdomain $HOST_NAME
EOF
# default cursor theme (otherwise apps and VM viewers fall back to the X11 "X" cursor)
printf '[Icon Theme]\nInherits=Adwaita\n' | install -Dm644 /dev/stdin "$MNT/usr/share/icons/default/index.theme"
cat > "$MNT/etc/systemd/zram-generator.conf" <<'EOF'
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
EOF

# bootloader: systemd-boot
# Next to another OS, the EFI partition's fallback loader (EFI/BOOT/BOOTX64.EFI, Windows' own copy of
# its boot manager) and an existing loader.conf are kept: bootctl would replace them.
loader_conf="$MNT$BOOT_MNT/loader/loader.conf"
fallback="$MNT$BOOT_MNT/EFI/BOOT/BOOTX64.EFI"; fallback_keep=""
if [[ $INSTALL_MODE == free ]]; then
    [[ -f $fallback ]] && { fallback_keep=$(mktemp); cp "$fallback" "$fallback_keep"; }
    [[ -f $loader_conf ]] && cp -n "$loader_conf" "$loader_conf.before-arch"
fi
if [[ $BOOT_MNT == /efi ]]; then
    in_chroot "bootctl install --esp-path=/efi --boot-path=/boot"
else
    in_chroot "bootctl install"
fi
[[ -n $fallback_keep ]] && { cp "$fallback_keep" "$fallback"; rm -f "$fallback_keep"; }
# The firmware's own boot entry. bootctl doesn't write it from a chroot any more (systemd 258+), and next to another
# system nothing else would start this one: the fallback loader belongs to the other system.
# With Secure Boot support, secure-boot makes its own entry instead ("Arch Linux (shim)").
efi_uuid=$(blkid -s PARTUUID -o value "$P_EFI")
our_entry() { efibootmgr 2>/dev/null | grep -i "Linux Boot Manager.*$efi_uuid" | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\).*/\1/p' | head -1 || true; }
boot_entry() {
    if [[ -z $(our_entry) ]]; then
        efibootmgr -q --create --disk "$DISK" --part "$(cat "/sys/class/block/${P_EFI##*/}/partition")" \
            --label "Linux Boot Manager" --loader '\EFI\systemd\systemd-bootx64.efi' || true
    fi
    bootnum=$(our_entry)
    if [[ -n $bootnum ]]; then
        efibootmgr -q --bootnext "$bootnum" 2>/dev/null || true    # also when the USB stick is still in
    elif [[ $INSTALL_MODE == free ]]; then
        warn "The firmware didn't take a boot entry. If the PC starts the other system, add one in its BIOS setup: EFI/systemd/systemd-bootx64.efi"
    fi
}
[[ $SECURE_BOOT == yes ]] || boot_entry
root_uuid=$(blkid -s UUID -o value "$DEV_ROOT")
root_args="root=UUID=$root_uuid"; root_flags=""
[[ $SNAPSHOTS == yes ]] && root_flags=" rootflags=subvol=@"
if [[ $ENCRYPT == yes ]]; then
    luks_uuid=$(blkid -s UUID -o value "$P_ROOT")
    luks_opts=discard; [[ $unlock == tpm ]] && luks_opts+=",tpm2-device=auto"
    root_args="rd.luks.name=$luks_uuid=root rd.luks.options=$luks_uuid=$luks_opts root=/dev/mapper/root"
fi
root_args+=$root_flags
initrds=""; for u in "${ucode[@]}"; do initrds+="initrd  /$u.img"$'\n'; done
# loader.conf lives on the EFI partition; the entries + kernels on /boot (the same one, or XBOOTLDR).
# systemd-boot finds Windows (EFI/Microsoft/Boot/bootmgfw.efi) by itself and lists it.
mkdir -p "$MNT$BOOT_MNT/loader" "$MNT/boot/loader/entries"
# next to another system: entries named after the host, so two installs (or another distro's
# systemd-boot entries, which the menu also shows) can't clash on "arch.conf"
entry_id=arch entry_title="Arch Linux"
if [[ $INSTALL_MODE == free ]]; then
    h=${HOST_NAME//[^a-zA-Z0-9_-]/}; entry_id="arch-${h:-free}" entry_title="Arch Linux ($HOST_NAME)"
fi
cat > "$loader_conf" <<EOF
default  ${entry_id}.conf
timeout  $( [[ $windows == yes || $INSTALL_MODE == free ]] && echo 5 || echo 3 )
console-mode max
editor   no
EOF
for kind in "" "-fallback"; do
    [[ -n $kind && ! -f $MNT/boot/initramfs-linux$kind.img ]] && continue      # mkinitcpio builds none by default since 2025
    cat > "$MNT/boot/loader/entries/$entry_id$kind.conf" <<EOF
title   ${entry_title}${kind:+ (fallback initramfs)}
linux   /vmlinuz-linux
${initrds}initrd  /initramfs-linux$kind.img
options $root_args rw${kind:- quiet}
EOF
done
# the spare kernel (linux-lts): same options, picked in the menu when the normal one doesn't start
if [[ -f $MNT/boot/vmlinuz-linux-lts && -f $MNT/boot/initramfs-linux-lts.img ]]; then
    sed -e "s#^title .*#title   ${entry_title} (LTS, spare kernel)#" -e 's#^linux .*#linux   /vmlinuz-linux-lts#' \
        -e 's#^initrd  */initramfs-linux\.img$#initrd  /initramfs-linux-lts.img#' \
        "$MNT/boot/loader/entries/$entry_id.conf" > "$MNT/boot/loader/entries/$entry_id-lts.conf"
    # the menu of system/usr/local/bin/snapshots, inside the spare kernel's initramfs
    [[ $SNAPSHOTS == yes ]] && sed -e 's/^title .*/title   Go back to an earlier state/' -e '/^options/ { s/ quiet\b//; s/$/ snapshots.restore/ }' \
        "$MNT/boot/loader/entries/$entry_id-lts.conf" > "$MNT/boot/loader/entries/$entry_id-restore.conf"
fi
if [[ $INSTALL_MODE == free ]]; then
    # e.g. EFI/ubuntu/shimx64.efi (GRUB). The entry has to live on the EFI partition next to its file.
    esp_root="$MNT$BOOT_MNT"
    for d in "$esp_root"/EFI/*/; do
        vendor=$(basename "$d")
        case ${vendor,,} in microsoft|systemd|boot|linux|tools|arch-shim) continue ;; esac
        ldr=""
        for f in shimx64.efi grubx64.efi; do
            ldr=$(find "$d" -maxdepth 1 -iname "$f" -print -quit); [[ -n $ldr ]] && break
        done
        [[ -n $ldr ]] || ldr=$(find "$d" -maxdepth 1 -iname '*.efi' ! -iname 'mm*.efi' ! -iname 'fb*.efi' -print -quit)
        [[ -n $ldr ]] || continue
        kind=""; [[ ${ldr,,} == *shim* || ${ldr,,} == *grub* ]] && kind=" (GRUB)"
        name=${vendor^}; [[ ${vendor,,} == opensuse ]] && name=openSUSE
        mkdir -p "$esp_root/loader/entries"
        printf 'title   %s\nefi     %s\n' "$name$kind" "${ldr#"$esp_root"}" \
            > "$esp_root/loader/entries/other-${vendor,,}.conf"
        info "Boot menu: added $name$kind (${ldr#"$esp_root"})"
    done
fi
# Microsoft Surface: the touchscreen and pen (IPTS, Surface Pro 4 and later) only work with the
# linux-surface kernel + iptsd, from the linux-surface project's own repository (online installs).
# Its boot entry is a copy of the normal one with the kernel files swapped; the normal kernel stays
# in the menu as a fallback.
# Not the Surface Go line: its touchscreen and pen are ordinary (ELAN, I2C) and work with the normal kernel.
if [[ $(cat /sys/class/dmi/id/sys_vendor 2>/dev/null) == "Microsoft Corporation" \
      && $(cat /sys/class/dmi/id/product_name 2>/dev/null) == Surface* \
      && $(cat /sys/class/dmi/id/product_name 2>/dev/null) != "Surface Go"* ]]; then
    if [[ $OFFLINE == yes ]]; then
        warn "Surface: touch and pen need the linux-surface kernel, which isn't on this offline USB."
        warn "After the first boot, online: see https://github.com/linux-surface/linux-surface/wiki/Installation-and-Setup#arch"
    else
        info "Surface: adding the linux-surface kernel + iptsd (touchscreen and pen)"
        if in_chroot "curl -fsSL https://raw.githubusercontent.com/linux-surface/linux-surface/master/pkg/keys/surface.asc | pacman-key --add - \
                && pacman-key --lsign-key 56C464BAAC421453" >/dev/null 2>&1; then
            printf '\n[linux-surface]\nServer = https://pkg.surfacelinux.com/arch/\n' >> "$MNT/etc/pacman.conf"
            if in_chroot "pacman -Sy --noconfirm --needed linux-surface linux-surface-headers iptsd" \
               && [[ -f $MNT/boot/vmlinuz-linux-surface && -f $MNT/boot/initramfs-linux-surface.img ]]; then
                sed -e "s#^title .*#title   ${entry_title} (Surface kernel)#" \
                    -e 's#^linux .*#linux   /vmlinuz-linux-surface#' \
                    -e 's#^initrd  */initramfs-linux\.img$#initrd  /initramfs-linux-surface.img#' \
                    "$MNT/boot/loader/entries/$entry_id.conf" > "$MNT/boot/loader/entries/$entry_id-surface.conf"
                if grep -q 'initramfs-linux-surface.img' "$MNT/boot/loader/entries/$entry_id-surface.conf"; then
                    sed -i "s/^default .*/default  ${entry_id}-surface.conf/" "$loader_conf"
                else
                    warn "Surface: couldn't write its boot entry; booting the normal kernel."
                    rm -f "$MNT/boot/loader/entries/$entry_id-surface.conf"
                fi
            else
                warn "Surface: installing linux-surface failed; touch/pen won't work until it's installed."
            fi
        else
            warn "Surface: couldn't add the linux-surface signing key; skipping (touch/pen won't work yet)."
        fi
    fi
    # Surface Pro 4: at iptsd's defaults a finger often vanished for 20-50 ms and came back as a new
    # touch (swipes chopped up, gestures missed); measured on one, these settings fixed it (2026-12-05).
    # Written even offline, ready for when iptsd gets installed.
    if [[ $(cat /sys/class/dmi/id/product_name 2>/dev/null) == "Surface Pro 4" ]]; then
        mkdir -p "$MNT/etc/iptsd.d"
        printf '%s\n' "# Surface Pro 4: fingers dropped out mid-touch at the defaults (24 / 20 / 0.2 / 2.5)" \
            "[Contacts]" "ActivationThreshold = 20" "DeactivationThreshold = 16" "SizeMin = 0.1" "AspectMax = 3.5" \
            > "$MNT/etc/iptsd.d/50-touch-tuning.conf"
    fi
fi
if [[ $nvidia == yes ]]; then
    info "NVIDIA: early KMS, compositor VRAM profile, suspend services"
    # Wayland compositors want the NVIDIA DRM driver loaded early (avoids black screen / flicker at login)
    sed -i -E 's/^MODULES=\(\)/MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)/; /^HOOKS=/ s/ kms / /' "$MNT/etc/mkinitcpio.conf"
    sed -i '/^options / s/$/ nvidia_drm.modeset=1/' "$MNT"/boot/loader/entries/"$entry_id"*.conf
    # NVIDIA reserves a large buffer pool per Wayland compositor; this profile (from the niri docs)
    # cuts niri's VRAM use from ~1 GB to ~100 MB.
    install -Dm644 /dev/stdin "$MNT/etc/nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json" <<'EOF'
{
    "rules": [
        { "pattern": { "feature": "procname", "matches": "niri" }, "profile": "Limit Free Buffer Pool On Wayland Compositors" },
        { "pattern": { "feature": "procname", "matches": "umbriel" }, "profile": "Limit Free Buffer Pool On Wayland Compositors" }
    ],
    "profiles": [
        { "name": "Limit Free Buffer Pool On Wayland Compositors", "settings": [ { "key": "GLVidHeapReuseRatio", "value": 0 } ] }
    ]
}
EOF
fi
[[ $ENCRYPT == yes ]] && sed -i '/^HOOKS=/ s/ block / block sd-encrypt /' "$MNT/etc/mkinitcpio.conf"
if [[ $SNAPSHOTS == yes ]]; then
    sys="$SCRIPT_DIR/../system"
    install -Dm755 "$sys/usr/local/bin/snapshots" "$MNT/usr/local/bin/snapshots"
    install -Dm644 "$sys/etc/initcpio/install/snapshots" "$MNT/etc/initcpio/install/snapshots"
    install -Dm644 "$sys/etc/systemd/system/snapshots-restore.service" "$MNT/etc/systemd/system/snapshots-restore.service"
    sed -i '/^HOOKS=/ s/ filesystems/ snapshots filesystems/' "$MNT/etc/mkinitcpio.conf"
fi
in_chroot "mkinitcpio -P" >/dev/null
if [[ $ENCRYPT == yes ]]; then
    pwfile="$MNT/root/.luks-pw"; install -m600 /dev/null "$pwfile"; printf '%s' "$LUKS_PASSWORD" > "$pwfile"
    # Recovery key: opens / if both the TPM and the password fail. Shown at the end; keep it safe.
    recovery_key=$(in_chroot "systemd-cryptenroll --unlock-key-file=/root/.luks-pw --recovery-key $P_ROOT" 2>/dev/null \
                   | grep -E -o '([a-z]{8}-){7}[a-z]{8}' | head -1 || true)
    [[ -n $recovery_key ]] || warn "Couldn't create a LUKS recovery key; the disk password still works."
    if [[ $unlock == secureboot ]]; then      # a second key, for "secure-boot" to set up the TPM later; it deletes it then
        install -d -m700 "$MNT/etc/secureboot"
        ( umask 077; head -c 64 /dev/urandom > "$MNT/etc/secureboot/disk.key" )
        cryptsetup luksAddKey --key-file="$pwfile" "$P_ROOT" "$MNT/etc/secureboot/disk.key"
    fi
    if [[ $unlock == tpm ]]; then
        # bound to PCR 7 (Secure Boot state): survives kernel updates; after firmware/Secure Boot
        # changes it asks for the password once, then re-enroll (see ~/DISK-ENCRYPTION.txt)
        if in_chroot "systemd-cryptenroll --unlock-key-file=/root/.luks-pw --tpm2-device=auto --tpm2-pcrs=7 $P_ROOT" >/dev/null 2>&1; then
            info "TPM2 enrolled: / unlocks by itself at boot"
        else
            warn "TPM2 enrollment failed; / will ask for the disk password at boot."; unlock=password
        fi
    fi
    shred -u "$pwfile"
fi

# user
groups=wheel
for g in docker libvirt kvm input video; do in_chroot "getent group $g" >/dev/null && groups+=",$g"; done
if [[ $KEEP_HOME == yes ]]; then keep_home_useradd; else in_chroot "useradd -m -G $groups -s /bin/zsh $USERNAME"; fi
printf '%s:%s\n' "$USERNAME" "$USER_PASSWORD" | arch-chroot "$MNT" chpasswd
in_chroot "passwd -l root" >/dev/null
echo '%wheel ALL=(ALL:ALL) ALL' > "$MNT/etc/sudoers.d/10-wheel"
chmod 440 "$MNT/etc/sudoers.d/10-wheel"
# on-screen keyboard + controller mouse mode (scripts/input/) create virtual input devices:
# let the logged-in user open /dev/uinput (Steam and Sunshine ship the same rule)
echo 'KERNEL=="uinput", SUBSYSTEM=="misc", TAG+="uaccess", OPTIONS+="static_node=uinput"' \
    | install -Dm644 /dev/stdin "$MNT/etc/udev/rules.d/60-uinput-user.rules"

# desktop defaults (users can still change them)
# dark mode system-wide and no minimize/maximize/close buttons on windows: Firefox, GTK4/libadwaita apps and the desktop portal follow this
install -Dm644 /dev/stdin "$MNT/etc/dconf/profile/user" <<'EOF'
user-db:user
system-db:local
EOF
install -Dm644 /dev/stdin "$MNT/etc/dconf/db/local.d/00-arch-desktop" <<'EOF'
[org/gnome/desktop/interface]
color-scheme='prefer-dark'

[org/gnome/desktop/wm/preferences]
button-layout=':'
EOF
in_chroot "dconf update"
# Firefox: vertical tabs and dark websites by default (autoconfig accepts any pref, unlike policies.json)
if [[ -d "$MNT/usr/lib/firefox" ]]; then
    install -Dm644 /dev/stdin "$MNT/usr/lib/firefox/defaults/pref/arch-desktop-autoconfig.js" <<'EOF'
pref("general.config.filename", "arch-desktop.cfg");
pref("general.config.obscure_value", 0);
EOF
    install -Dm644 /dev/stdin "$MNT/usr/lib/firefox/arch-desktop.cfg" <<'EOF'
// Arch desktop defaults, set by the installer. These are defaults: change them in Firefox as usual.
defaultPref("sidebar.revamp", true);
defaultPref("sidebar.verticalTabs", true);
defaultPref("layout.css.prefers-color-scheme.content-override", 0);
EOF
fi

# firewall: every network starts as "nothing can connect to this PC"; scripts/firewall.sh home opens SSH, KDE Connect,
# Syncthing, Sunshine... on the networks its owner trusts. Tailscale counts as home. Rules: system/etc/firewalld
fw_src="$SCRIPT_DIR/../system/etc/firewalld"
for d in zones services; do
    install -d -m750 "$MNT/etc/firewalld" "$MNT/etc/firewalld/$d"
    install -m644 "$fw_src/$d"/*.xml "$MNT/etc/firewalld/$d/"
done
# strict (the default) can drop Tailscale's own IPv6 packets while an exit node is in use
sed -i 's/^IPv6_rpfilter=.*/IPv6_rpfilter=loose/' "$MNT/etc/firewalld/firewalld.conf"
if [[ $SSH == yes ]]; then     # chosen in the installer, so it has to work on the first start with nobody at the PC
    in_chroot "firewall-offline-cmd -q --zone=public --add-service=ssh" && touch "$MNT/etc/firewalld-ssh-everywhere" \
        || warn "couldn't open SSH in the firewall; on the PC itself: ~/scripts/firewall.sh ssh everywhere"
fi
in_chroot "firewall-offline-cmd --check-config" >/dev/null || warn "firewalld doesn't accept its rules: check with sudo firewall-cmd --check-config"

# services
svc=(NetworkManager firewalld sddm bluetooth fstrim.timer systemd-timesyncd systemd-boot-update paccache.timer)
[[ $nvidia == yes ]] && svc+=(nvidia-suspend nvidia-resume nvidia-hibernate)
for s in qemu-guest-agent vboxservice vmtoolsd; do [[ -e "$MNT/usr/lib/systemd/system/$s.service" ]] && svc+=("$s"); done
# Docker and libvirt start on first use (socket activation), not at every boot: less background work and
# battery drain. Containers that must come back after a reboot need: sudo systemctl enable docker.service
for s in docker libvirtd; do [[ -e "$MNT/usr/lib/systemd/system/$s.socket" ]] && svc+=("$s.socket"); done
# printing: CUPS starts when something prints; avahi finds network printers. mdns_minimal lets programs
# look up the ".local" names those printers use.
for s in cups.socket cups.path avahi-daemon.service; do [[ -e "$MNT/usr/lib/systemd/system/$s" ]] && svc+=("$s"); done
if ! grep -q mdns "$MNT/etc/nsswitch.conf"; then
    sed -i -E '/^hosts:/ s/ (resolve|files|dns)/ mdns_minimal [NOTFOUND=return] \1/' "$MNT/etc/nsswitch.conf"
fi
# virus definitions for rofi "Check Download": fetched once a day (none on the ISO; before the first time: sudo freshclam)
[[ -e "$MNT/usr/lib/systemd/system/clamav-freshclam-once.timer" ]] && svc+=(clamav-freshclam-once.timer)
if has_app remote; then svc+=(tailscaled); fi
[[ $SNAPSHOTS == yes ]] && svc+=(snapper-cleanup.timer btrfs-scrub@-.timer)
if [[ $SSH == yes ]]; then svc+=(sshd); fi
in_chroot "systemctl enable ${svc[*]}" 2>&1 | grep -v '^Created symlink' || true

# Power button = sleep. systemd's default is to shut down; niri takes the button over and sleeps, but Umbriel and the
# login screen don't, so there a tap turned a tablet or laptop off. In a VM the host uses this button to shut it down.
if ! systemd-detect-virt -q --vm; then
    install -Dm644 /dev/stdin "$MNT/etc/systemd/logind.conf.d/10-power-key.conf" <<'EOF'
# A short press on the power button sleeps. To shut down instead: HandlePowerKey=poweroff, then restart.
[Login]
HandlePowerKey=suspend
EOF
fi

# makepkg's default OPTIONS include `debug`, so every AUR build also made a *-debug package
# that yay then installed. Turn it off for the installer's builds and for later `yay` runs.
mkdir -p "$MNT/etc/makepkg.conf.d"
printf '%s\n' '# arch-desktop installer: no separate *-debug packages for AUR builds' \
    'OPTIONS=("${OPTIONS[@]/#debug/!debug}")' > "$MNT/etc/makepkg.conf.d/no-debug.conf"

# ---------------------------------------------------------------- AUR (online only)
if (( ${#aur[@]} )); then
    info "Building AUR packages with yay: ${aur[*]}"
    echo "$USERNAME ALL=(ALL) NOPASSWD: ALL" > "$MNT/etc/sudoers.d/99-installer"
    as_user "git clone -q https://aur.archlinux.org/yay-bin.git /tmp/yay-bin && cd /tmp/yay-bin && makepkg -si --noconfirm"
    rest=(); for p in "${aur[@]}"; do [[ $p == yay ]] || rest+=("$p"); done
    # Rust crates pinned to old openssl-sys (e.g. wttrbar) refuse OpenSSL 4; build them against openssl-3.
    ssl_env="OPENSSL_INCLUDE_DIR=/usr/include/openssl-3 OPENSSL_LIB_DIR=/usr/lib/openssl-3"
    # Quickshell (C++) and pwvucontrol (Rust) need ~1-1.5 GB per compile job: on small machines
    # (Surface Pro 4: 4 cores, 4 GB, the live ISO itself in RAM, no swap) -j4 ran out of memory and
    # both were silently missing after install. So: one job per ~1.5 GB of RAM, a temporary swap
    # file on the new disk while building, and failed packages retried once with a single job.
    # The limit has to reach every build tool: MAKEFLAGS is only read by make; Quickshell builds with
    # CMake + Ninja (CMAKE_BUILD_PARALLEL_LEVEL, else Ninja runs nproc+2 jobs whatever MAKEFLAGS says)
    # and Rust with cargo (CARGO_BUILD_JOBS). Low-memory machines keep the limit for later `yay` runs.
    mem_kb=$(awk '/^MemTotal/ {print $2}' /proc/meminfo)
    jobs=$(( mem_kb / 1500000 )); (( jobs < 1 )) && jobs=1; (( jobs > $(nproc) )) && jobs=$(nproc)
    jobs_env() { echo "MAKEFLAGS=-j$1 CMAKE_BUILD_PARALLEL_LEVEL=$1 CARGO_BUILD_JOBS=$1"; }
    if (( jobs < $(nproc) )); then
        printf '%s\n' "# arch-desktop installer: $(( mem_kb / 1024 / 1024 + 1 )) GB RAM, ~1.5 GB per compile job, so at most $jobs at once" \
            "# (more ran out of memory building Quickshell). Delete this file after adding RAM." \
            "MAKEFLAGS=\"-j$jobs\"" "export CMAKE_BUILD_PARALLEL_LEVEL=$jobs CARGO_BUILD_JOBS=$jobs" \
            > "$MNT/etc/makepkg.conf.d/jobs.conf"
    fi
    # A single file of lsfg-vk needs 8 GB to compile (measured 2026-12: gcc 16, lsfg-vk 2.1), whatever the job
    # limit. So RAM + swap = 14 GB, on the new partition with the most room (leaving 6 GB of it free).
    swapf=""; swap_mb=$(( 14336 - mem_kb / 1024 ))
    if (( swap_mb > 0 )) && ! swapon --show=NAME --noheadings | grep -q .; then
        read -r room dir < <(df -BM --output=avail,target "$MNT/var/tmp" "$MNT/home" | tail -n +2 | sort -rn | head -1)
        room=$(( ${room%M} - 6144 )); (( swap_mb > room )) && swap_mb=$room
        swapf="$dir/.installer.swap"
        [[ $dir != "$MNT/home" && $SNAPSHOTS == yes ]] && swapf="$MNT/swap/.installer.swap"
        if (( swap_mb > 512 )) && make_swap "$swapf" "$swap_mb" 2>/dev/null && swapon "$swapf"; then
            info "$(( mem_kb / 1024 / 1024 + 1 )) GB of memory: $(( (swap_mb + 512) / 1024 )) GB temporary swap for the AUR builds, $jobs build job(s)"
        else rm -f "$swapf"; swapf=""; fi
    fi
    as_user "env $(jobs_env $jobs) $ssl_env yay -S --needed --noconfirm --answerdiff None --answerclean None --removemake ${rest[*]}" \
        || warn "yay reported errors, checking which AUR packages are missing"
    retry=(); for p in "${rest[@]}"; do in_chroot "pacman -Q $p" >/dev/null 2>&1 || retry+=("$p"); done
    if (( ${#retry[@]} )); then
        info "Retrying with one build job: ${retry[*]}"
        as_user "env $(jobs_env 1) $ssl_env yay -S --needed --noconfirm --answerdiff None --answerclean None --removemake ${retry[*]}" || true
    fi
    # Umbriel's overview can't be scrolled by finger yet: rebuild it with our fix (the offline ISO has it ready-made)
    if [[ $DESKTOPS != niri ]] && has_app touch; then
        cp -r "$SCRIPT_DIR/../home/scripts/umbriel/touch-fix" "$MNT/var/tmp/touch-fix"
        as_user "env $(jobs_env $jobs) bash /var/tmp/touch-fix/executable_umbriel-touch.sh install" \
            || warn "Umbriel stays the official version (no scrolling by finger in its overview)."
        rm -rf "$MNT/var/tmp/touch-fix"
    fi
    [[ -n $swapf ]] && { swapoff "$swapf"; rm -f "$swapf"; }
    rm -f "$MNT/etc/sudoers.d/99-installer"
    for p in "${rest[@]}"; do in_chroot "pacman -Q $p" >/dev/null 2>&1 || aur_failed+=("$p"); done
fi
rm -f "$skip_modules"; rmdir --ignore-fail-on-non-empty "${skip_modules%/*}"

# ---------------------------------------------------------------- dotfiles + theme
info "Applying dotfiles from $DOTFILES_REPO"
# staged in /var/tmp: arch-chroot mounts a fresh tmpfs over the target's /tmp
stage=/var/tmp/installer; mkdir -p "$MNT$stage"
cp "$THEME_FILE" "$MNT$stage/theme.json"
src="$DOTFILES_REPO"
if [[ -d "$DOTFILES_REPO" ]]; then   # local snapshot (offline ISO): copy it into the target
    cp -a "$DOTFILES_REPO" "$MNT$stage/dotfiles"; src="file://$stage/dotfiles"
fi
in_chroot "chown -R $USERNAME: $stage"
# KEEP_SETTINGS=yes (reinstall with /home kept): the desktop settings in the home folder stay as they are
[[ $KEEP_HOME == yes ]] || KEEP_SETTINGS=no
if [[ $KEEP_SETTINGS == yes ]]; then info "Keeping the desktop settings that are in /home"
elif [[ $KEEP_HOME == yes && -d "$MNT/home/$USERNAME/.config" ]]; then
    keep_home_move_dotfiles
    as_user "chezmoi init '$src'"
    keep_home_copy_managed
    as_user "chezmoi apply --force"
else as_user "chezmoi init --apply '$src'"; fi
# installed from a local snapshot: future updates come from the repo's real address instead
if [[ -d "$DOTFILES_REPO" && -n "$DOTFILES_UPDATE_URL" && $KEEP_SETTINGS == no ]]; then
    as_user "git -C ~/.local/share/chezmoi remote set-url origin '$DOTFILES_UPDATE_URL'" \
        && info "Dotfile updates: $DOTFILES_UPDATE_URL (chezmoi update, or rofi \"Update\")" \
        || warn "couldn't set the dotfiles update address; later: chezmoi git -- remote set-url origin $DOTFILES_UPDATE_URL"
fi
# nvim plugins prebuilt by build-offline-repo.sh (otherwise nvim installs them on first start online)
if [[ $OFFLINE == yes && -f "$OFFLINE_REPO/nvim-plugins.tar.zst" && ! -d "$MNT/home/$USERNAME/.local/share/nvim" ]]; then
    as_user "mkdir -p ~/.local/share/nvim"
    tar -C "$MNT/home/$USERNAME/.local/share/nvim" --zstd -xf "$OFFLINE_REPO/nvim-plugins.tar.zst" \
        && in_chroot "chown -R $USERNAME: /home/$USERNAME/.local/share/nvim" \
        || warn "nvim plugins couldn't be unpacked; nvim installs them on first start with internet."
fi
# Pokedaisy (GB/GBA/DS, not packaged): from the offline repo, else downloaded from pokedaisy.com
if has_app emulators && [[ ! -d "$MNT/home/$USERNAME/.local/share/pokedaisy/app" ]]; then
    pd=""
    if [[ $OFFLINE == yes && -f "$OFFLINE_REPO/pokedaisy-linux-x86_64.zip" ]]; then
        cp "$OFFLINE_REPO/pokedaisy-linux-x86_64.zip" "$MNT$stage/" && in_chroot "chown $USERNAME: $stage/pokedaisy-linux-x86_64.zip"
        pd="$stage/pokedaisy-linux-x86_64.zip"
    fi
    as_user "~/scripts/games/install-pokedaisy.sh $pd" \
        || warn "Pokedaisy wasn't installed; later run ~/scripts/games/install-pokedaisy.sh with internet."
fi
# Sunshine: a default config (its web UI asks for a username/password on first visit)
if has_app streaming; then
    as_user "mkdir -p ~/.config/sunshine && [ -f ~/.config/sunshine/sunshine.conf ] || cat > ~/.config/sunshine/sunshine.conf" <<EOF
# Sunshine: stream this PC to Moonlight. Settings: https://localhost:47990 (first visit: pick a
# username + password, then pair Artemis / Moonlight there with the PIN it shows). The desktop starts Sunshine at login.
capture = kms
# Stream one screen only, e.g. an HDMI dummy plug (niri msg outputs lists the names). The stream
# hook then switches it to the resolution/refresh Moonlight asks for:
# output_name = HDMI-A-1
# stream hook: keeps the PC from locking while a client is connected, touch-mode.sh STREAM_AUTOSTART
global_prep_cmd = [{"do":"/home/$USERNAME/scripts/sunshine-prep.sh do","undo":"/home/$USERNAME/scripts/sunshine-prep.sh undo"}]
EOF
fi
# rofi-contrast runs directly: wal -o starts its script detached, which the chroot can cut short
[[ $KEEP_SETTINGS == yes && -d "$MNT/home/$USERNAME/.cache/wal" ]] || as_user "wal -n -s -t -e -q --theme $stage/theme.json && python3 \$HOME/scripts/rofi-contrast.py" || warn "pywal theme failed; colors fall back to defaults."
rm -rf "${MNT:?}$stage"

# login screen theme matching the lock screen. Both start black; rofi "Lock Screen Image" sets a picture for both.
sys_src="$SCRIPT_DIR/../system"
if [[ -d "$sys_src/usr/share/sddm/themes/niri-lock" ]]; then
    cp -r "$sys_src/usr/share/sddm/themes/niri-lock" "$MNT/usr/share/sddm/themes/"
    install -Dm644 "$sys_src/etc/sddm.conf.d/10-theme.conf" "$MNT/etc/sddm.conf.d/10-theme.conf"
fi
[[ $KEEP_SETTINGS == yes && -e "$MNT/home/$USERNAME/.config/lock-screen/image" ]] || as_user "mkdir -p ~/.config/lock-screen && echo black > ~/.config/lock-screen/image"

# Secure Boot: shim + signed boot files (after the AUR step: shim-signed-bin comes from there on online installs)
if [[ -d $sys_src ]]; then      # always there, so it can also be set up later: sudo secure-boot setup
    install -Dm755 "$sys_src/usr/local/bin/secure-boot" "$MNT/usr/local/bin/secure-boot"
    install -Dm644 "$sys_src/etc/systemd/system/secure-boot-tpm.service" "$MNT/etc/systemd/system/secure-boot-tpm.service"
    install -Dm644 "$sys_src/etc/pacman.d/hooks/95-secure-boot.hook" "$MNT/etc/pacman.d/hooks/95-secure-boot.hook"
fi
if [[ $SECURE_BOOT == yes ]]; then
    info "Getting ready for Secure Boot"
    sb_entry="$MNT/boot/loader/entries/$entry_id.conf"
    sb_args=(--id "$entry_id" --cmdline "$(sed -n 's/^options *//p' "$sb_entry")")
    [[ $INSTALL_MODE == free ]] && sb_args+=(--keep-fallback)
    if ! arch-chroot "$MNT" env QUIET=1 secure-boot setup "${sb_args[@]}"; then
        warn "Secure Boot could NOT be prepared: leave it off in the BIOS. The system itself is fine."
        warn "Try again on the new system: sudo secure-boot setup"
        SECURE_BOOT=no; [[ $unlock == secureboot ]] && unlock=password
        boot_entry
    fi
fi

# Automatic login. The lock screen is what makes this acceptable: niri and Umbriel run
# "lock.sh --if-autologin" at startup, which reads the [Autologin] section below. No Quickshell
# (its AUR build can fail) = no lock screen, so then it stays off.
if [[ $AUTOLOGIN != no ]]; then
    if [[ -x "$MNT/usr/bin/quickshell" && -x "$MNT/home/$USERNAME/scripts/quickshell/lock.sh" ]]; then
        first=niri; [[ $DESKTOPS == umbriel ]] && first=umbriel
        # Session empty = the desktop used last, so choosing another one at the login screen (after a
        # logout) sticks. SDDM has no "last" yet on a new system and would show the login screen: give it one.
        if [[ $AUTOLOGIN == ondemand ]]; then
            # "sudo remote-login" over SSH, without a password for exactly that command; the link points
            # to nothing (= no automatic login) except while remote-login runs
            install -Dm755 "$sys_src/usr/local/bin/remote-login" "$MNT/usr/local/bin/remote-login"
            ln -sfn /run/remote-login.conf "$MNT/etc/sddm.conf.d/99-remote-login.conf"
            echo "$USERNAME ALL=(root) NOPASSWD: /usr/local/bin/remote-login \"\"" \
                | install -Dm440 /dev/stdin "$MNT/etc/sudoers.d/remote-login"
            in_chroot "visudo -cqf /etc/sudoers.d/remote-login" || { rm -f "$MNT/etc/sudoers.d/remote-login"; warn "sudo rule for remote-login not accepted; it will ask for your password."; }
        else
        install -Dm644 /dev/stdin "$MNT/etc/sddm.conf.d/20-autologin.conf" <<EOF
# Log in without a password at startup; the lock screen comes up right after. Delete this file to
# get the login screen back.
[Autologin]
User=$USERNAME
Session=
EOF
        fi
        printf '[Last]\nSession=/usr/share/wayland-sessions/%s.desktop\nUser=%s\n' "$first" "$USERNAME" \
            | install -Dm600 /dev/stdin "$MNT/var/lib/sddm/state.conf"
        in_chroot "chown sddm:sddm /var/lib/sddm /var/lib/sddm/state.conf"
    else
        warn "Automatic login / login over SSH NOT set up: the lock screen (Quickshell) isn't installed, the PC would start unlocked."
        AUTOLOGIN=no
    fi
fi
# Wake-on-LAN on every wired card. A .link file replaces systemd's 99-default.link for the cards it
# matches, so its naming settings are repeated here.
if [[ $WOL == yes ]]; then
    install -Dm644 /dev/stdin "$MNT/etc/systemd/network/50-wake-on-lan.link" <<'EOF'
# Wake-on-LAN (magic packet) for wired network cards. Delete this file to turn it off.
# Check: sudo ethtool CARD | grep Wake-on     (g = on; card names: ip link)
[Match]
Type=ether
Kind=!*

[Link]
WakeOnLan=magic
NamePolicy=keep kernel database onboard slot path
AlternativeNamesPolicy=database onboard slot path mac
MACAddressPolicy=persistent
EOF
fi

hook="$sys_src/etc/pacman.d/hooks/papirus-folders.hook"
if [[ -f "$hook" ]]; then
    install -Dm644 "$hook" "$MNT/etc/pacman.d/hooks/papirus-folders.hook"
    in_chroot "papirus-folders -C paleorange --theme Papirus-Dark && papirus-folders -C paleorange --theme Papirus" >/dev/null 2>&1 || true
fi

as_user "xdg-user-dirs-update"
in_chroot "mandb -q" >/dev/null 2>&1 || true      # "man -k word" works from the first start, not only after the nightly run
# free books + a start page in ~/Documents/Guides, example pages for the tldr command (install/guides/)
guides=$(as_user 'd=$(xdg-user-dir DOCUMENTS); [ "$d" = "$HOME" ] && d=$HOME/Documents; echo "$d/Guides"' | tail -1)
if [[ ! -d "$MNT$guides" ]]; then      # already there after a reinstall that kept /home
info "Adding the guides"
from=""; [[ $OFFLINE == yes ]] && from=$OFFLINE_REPO/guides
GUIDES_OFFLINE=$OFFLINE bash "$SCRIPT_DIR/guides/get-guides.sh" "$MNT$guides" "$from" \
    || warn "some guides are missing; later: bash ~/.local/share/chezmoi/install/guides/get-guides.sh '$guides'"
cp "$SCRIPT_DIR/guides/Start here.html" "$MNT$guides/"
in_chroot "chown $USERNAME: '$(dirname "$guides")' && chown -R $USERNAME: '$guides'"
tldr_dir=/home/$USERNAME/.cache/tealdeer/tldr-pages/pages.en
if [[ -f "$MNT$guides/tldr-pages.en.zip" ]]; then
    mkdir -p "$MNT$tldr_dir"
    bsdtar -xf "$MNT$guides/tldr-pages.en.zip" -C "$MNT$tldr_dir" || warn "unpacking the tldr pages failed; later: tldr --update"
    rm -f "$MNT$guides/tldr-pages.en.zip"
    in_chroot "chown -R $USERNAME: /home/$USERNAME/.cache"
fi
fi
# frame native: no minimize/maximize/close buttons, like the other windows
# Obsidian: a starter vault (Home page, topics, two plugins) in ~/Documents/Notes, the folder of the rofi notes menu
if has_app office; then
    notes=$(dirname "$guides")/Notes
    if [[ -z $(ls -A "$MNT$notes" 2>/dev/null) ]]; then
        mkdir -p "$MNT$notes" "$MNT/home/$USERNAME/.config/obsidian"
        cp -r "$SCRIPT_DIR/obsidian/vault/." "$MNT$notes/"
        [[ -e $MNT/home/$USERNAME/.config/obsidian/obsidian.json ]] \
            || printf '{"frame":"native","vaults":{"%s":{"path":"%s","ts":%s000,"open":true}}}\n' "$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')" \
                "$notes" "$(date +%s)" > "$MNT/home/$USERNAME/.config/obsidian/obsidian.json"
        in_chroot "chown -R $USERNAME: /home/$USERNAME/.config/obsidian '$notes'"
    fi
fi
[[ -e "$MNT/home/$USERNAME/Pictures/Wallpapers/README.txt" ]] || as_user "mkdir -p ~/Pictures/Wallpapers && cat > ~/Pictures/Wallpapers/README.txt" <<'EOF'
Put your wallpapers in this folder (~/Pictures/Wallpapers).

Pick one with Mod+T (wallpaper picker), or Mod+Shift+T for a random one.
The color scheme follows the wallpaper automatically (pywal). Until you add
one, the desktop uses Gruvbox Dark colors. The startup wallpaper is already in
this folder; pick any other one and the colors will follow it.
EOF

# Startup wallpaper: copy it into ~/Pictures/Wallpapers and pre-select it in skwd's state, so
# skwd-walld restores it on the first login like any wallpaper picked with Mod+T.
start_wp=$(ls "$SCRIPT_DIR"/wallpapers/* 2>/dev/null | head -1 || true)
if [[ -n "$start_wp" && $KEEP_SETTINGS == no ]]; then
    wp_name=$(basename "$start_wp"); wp="/home/$USERNAME/Pictures/Wallpapers/$wp_name"
    [[ -e "$MNT$wp" ]] || install -Dm644 "$start_wp" "$MNT$wp"
    cache="$MNT/home/$USERNAME/.cache/skwd-wall-v2"; mkdir -p "$cache"
    printf '{"any":{"path":"%s","type":"static","we_id":""},"landscape":null,"portrait":null}\n' "$wp" > "$cache/last-applied.json"
    printf '{"mute":true,"path":"%s","thumb":"%s","type":"static","volume":20,"we_id":""}\n' "$wp" "$wp" > "$cache/last-wallpaper.json"
    cfg="$MNT/home/$USERNAME/.config/skwd-wall-v2/config.json"
    [[ -f "$cfg" ]] && python3 - "$cfg" "$wp_name" <<'PY'
import json, sys
p, name = sys.argv[1], sys.argv[2]
c = json.load(open(p))
c.setdefault("components", {}).setdefault("wallpaperSelector", {})["lastAppliedKey"] = "static:" + name
json.dump(c, open(p, "w"), indent=4)
PY
    in_chroot "chown $USERNAME: /home/$USERNAME/Pictures /home/$USERNAME/Pictures/Wallpapers '$wp' && chown -R $USERNAME: /home/$USERNAME/.cache /home/$USERNAME/.config/skwd-wall-v2"
fi

if [[ $ENCRYPT == yes ]]; then
    note="/home/$USERNAME/DISK-ENCRYPTION.txt"
    reenroll="sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 $P_ROOT"
    case $unlock in
        tpm) unlock_txt="automatic with the TPM; if the TPM refuses (BIOS update, Secure Boot change, other
hardware) it asks for the disk password. Without Secure Boot this does NOT protect the files if the
whole PC is stolen. To type the password at every start instead:
    sudo systemd-cryptenroll --wipe-slot=tpm2 $P_ROOT" ;;
        secureboot) reenroll="sudo secure-boot tpm"
            unlock_txt="the disk password at every start, until Secure Boot is on (BIOS). From the second start
after that the TPM opens it, but only for this signed system. Check: sudo secure-boot status" ;;
        *) unlock_txt="the disk password at every start." ;;
    esac
    {
        echo "This system's disk is encrypted (LUKS2): / on $P_ROOT, /home on $P_HOME."
        echo
        echo "Unlocking: $unlock_txt"
        echo "/home opens by itself with a key file inside the encrypted / (/etc/cryptsetup-keys.d/home.key)."
        echo
        echo "RECOVERY KEY (opens / if the password is lost and the TPM refuses):"
        echo "    ${recovery_key:-(not created)}"
        echo
        echo ">>> Store this key somewhere safe (password manager, paper), then delete this file. <<<"
        echo "Without the password AND without the recovery key, the data is lost for good."
        echo
        if [[ $unlock != password ]]; then
            echo "Set up the TPM again after it stopped working (asks for the disk password):"
            echo "    $reenroll"
        fi
        echo "Change the disk password (both, with the same new one: a later reinstall that keeps /home asks for it):"
        echo "    sudo cryptsetup luksChangeKey $P_ROOT ; sudo cryptsetup luksChangeKey $P_HOME"
    } > "$MNT$note"
    in_chroot "chown $USERNAME: $note && chmod 600 $note"
fi

# ---------------------------------------------------------------- done
if (( ${#aur_failed[@]} )); then
    warn "These AUR packages failed to build: ${aur_failed[*]}"
    warn "After rebooting, retry with: yay -S ${aur_failed[*]}"
fi
# the install leaves a copy of every package in the cache (~3 GB; offline they are already on the stick)
rm -rf "${MNT:?}"/var/cache/pacman/pkg/*
[[ $KEEP_HOME == yes ]] && keep_home_verify
if [[ $SNAPSHOTS == yes ]]; then     # last, so nothing above made snapshots of a half-finished system
    snap_conf="$MNT/etc/snapper/configs/root"
    install -Dm640 "$MNT/usr/share/snapper/config-templates/default" "$snap_conf"
    # one before and after every pacman transaction, no hourly ones; the last 20, fewer (at least 4) when / gets full
    sed -i -E 's/^TIMELINE_CREATE=.*/TIMELINE_CREATE="no"/; s/^NUMBER_LIMIT=.*/NUMBER_LIMIT="4-20"/; s/^NUMBER_LIMIT_IMPORTANT=.*/NUMBER_LIMIT_IMPORTANT="2-6"/' "$snap_conf"
    mkdir -p "$MNT/etc/conf.d"; echo 'SNAPPER_CONFIGS="root"' > "$MNT/etc/conf.d/snapper"
    in_chroot "snapper --no-dbus create --cleanup-algorithm number --description 'fresh install'" \
        || warn "the first snapshot failed; check on the new system with: sudo snapper create"
fi
info "Unmounting"
# pacman-key leaves gpg-agent/keyboxd running inside the target, which can keep /mnt busy
gpgconf --homedir "$MNT/etc/pacman.d/gnupg" --kill all 2>/dev/null || true
cp "$LOG" "$MNT/var/log/arch-install.log"
sync
if ! umount -R "$MNT" 2>/dev/null; then
    sleep 3
    fuser -km "$MNT" 2>/dev/null || true
    umount -R "$MNT" 2>/dev/null || { umount -R -l "$MNT"; warn "Lazy unmount of $MNT (something kept it busy); the install itself is complete."; }
fi
if [[ $ENCRYPT == yes ]]; then
    cryptsetup close home 2>/dev/null || true; cryptsetup close root 2>/dev/null || true
    printf '\n%s==> Disk encryption:%s recovery key (also in ~/DISK-ENCRYPTION.txt on the new system):\n\n    %s\n\n' \
        "$c_warn" "$c_off" "${recovery_key:-(none created)}"
    echo "    Write it down or put it in a password manager. It's the only way in if the password is lost."
fi
if [[ $SECURE_BOOT == yes ]]; then
    printf '\n%s==> Secure Boot:%s the next start shows a blue screen ONCE. Press a key within 10 seconds, then:\n\n' "$c_warn" "$c_off"
    printf '      Enroll MOK  >  Continue  >  Yes  >  password  %s12345678%s  >  Reboot\n\n' "$c_ok" "$c_off"
    echo "    After that you can turn Secure Boot on in the BIOS, or leave it off: both work. On a Surface choose"
    echo "    \"Microsoft & 3rd party CA\". Missed the screen?  sudo secure-boot enroll   (state: sudo secure-boot status)"
    [[ $unlock == secureboot ]] && echo "    The disk asks for its password until Secure Boot is on, then the TPM opens it."
fi
if [[ $SNAPSHOTS == yes ]]; then
    printf '\n%s==> Snapshots%s are made before every update. If one breaks something: "Go back to an earlier state" in the boot\n' "$c_ok" "$c_off"
    echo "    menu, or  snapshots  in a terminal. /home isn't part of them: keep your own backup of your files."
fi
if has_app streaming; then
    printf '\n%s==> Streaming:%s Sunshine starts with the desktop. Open https://localhost:47990, pick a\n' "$c_ok" "$c_off"
    echo "    username + password, then pair Artemis / Moonlight (phone/TV/laptop) with the PIN it shows."
    if has_app moonlight; then echo "    Moonlight is installed here too, to stream another PC to this one."; fi
fi
if has_app remote; then
    printf '\n%s==> Tailscale%s is installed but off until you sign in:  sudo tailscale up --operator=%s\n' "$c_ok" "$c_off" "$USERNAME"
fi
if [[ $SSH == yes ]]; then
    printf '\n%s==> SSH%s logins are on:  ssh %s@ADDRESS   (off again: sudo systemctl disable --now sshd)\n' "$c_ok" "$c_off" "$USERNAME"
fi
printf '\n%s==> Firewall%s is on: %s can connect to this PC yet.\n' "$c_ok" "$c_off" "$([[ $SSH == yes ]] && echo "only SSH" || echo nothing)"
echo "    At home, run  ~/scripts/firewall.sh home  once$([[ $SSH == yes ]] && echo " (over SSH works too)"): it trusts the network you're on for"
echo "    Sunshine / Moonlight, KDE Connect, Syncthing, LocalSend, finding printers and SSH."
if [[ $SSH == yes ]]; then
    echo "    SSH is open on EVERY network, because you chose SSH logins. For a laptop, close it elsewhere"
    echo "    afterwards:  ~/scripts/firewall.sh ssh home   (then: home network + Tailscale only)"
fi
if (( ${#fp[@]} )); then
    printf '\n%s==> Fingerprint reader%s found. Add a finger after logging in:  fprintd-enroll   (unlocks the lock screen)\n' "$c_ok" "$c_off"
fi
if [[ $WOL == yes ]]; then
    printf '\n%s==> Wake-on-LAN%s is on for wired network cards. Address (MAC) for wake apps:\n' "$c_ok" "$c_off"
    if [[ -n $nics ]]; then sed 's/^/      /' <<<"$nics"; else echo "      (no wired card found)"; fi
    echo "    If the PC doesn't wake: turn on Wake-on-LAN / \"Power On By PCI-E\" in its BIOS and turn ErP /"
    echo "    Deep Sleep off. Moonlight learns the address when you pair, and then offers \"Wake PC\"."
fi
if [[ $AUTOLOGIN == ondemand ]]; then
    printf '\n%s==> Login from another device%s, after a start of this PC:\n\n      ssh %s@ADDRESS sudo remote-login\n\n' "$c_ok" "$c_off" "$USERNAME"
    echo "    It logs you in with the screen locked; then connect with Moonlight and type your password."
    echo "    The first time, also run  ~/scripts/firewall.sh home  over SSH, or the firewall blocks Moonlight."
    echo "    From outside your home network you also need Tailscale (or another VPN) on both devices."
fi
if [[ $AUTOLOGIN == yes ]]; then
    printf '\n%s==> Automatic login%s is on: the PC starts to the lock screen with %s already logged in.\n' "$c_warn" "$c_off" "$USERNAME"
    echo "    To turn it off: sudo rm /etc/sddm.conf.d/20-autologin.conf"
fi
dual_txt=""
[[ $DESKTOPS == both ]] && dual_txt=$'\n  Pick niri or Umbriel at the bottom left of the login screen (it remembers the last one).'
[[ -n $SHRINK_PART ]] && dual_txt+=$'\n  '"$SHRINK_PART is ${SHRINK_GIB} GiB smaller now, its files are all there."
[[ $KEEP_HOME == yes ]] && dual_txt+=$'\n  '"$kh_result"$'\n  Settings and program list of the old system: '"~/$old_dir"
[[ $INSTALL_MODE == free ]] && dual_txt+=$'\n  Your other partitions were left as they were. At every start a menu lets you pick\n  Arch or the other system (Arch after 5 s). If the other system is missing\n  there, choose it in the PC\'s boot menu (often F12/F11/Esc at power-on).'
virt=$(systemd-detect-virt 2>/dev/null || true)
if [[ -n "$virt" && "$virt" != none ]]; then
    cat <<EOF

${c_ok}Done!${c_off} Arch + ${desk_txt} is installed on $DISK.${dual_txt}

  This is a virtual machine: rebooting would start the installer ISO again.
    1. Power off (below).
    2. Remove the ISO from the VM's CD drive. In virt-manager: View > Details >
       SATA CDROM > Disconnect (or put the disk first under Boot Options).
    3. Start the VM and log in as $USERNAME.
  Or skip all that: type q, then run  boot-installed  to start it right away.
  Install log: /var/log/arch-install.log

EOF
    default=p
else
    cat <<EOF

${c_ok}Done!${c_off} Arch + ${desk_txt} is installed on $DISK.${dual_txt}

  Reboot and remove the USB stick when the screen goes dark; the new system starts
  either way (this PC is set to boot it next). Log in as $USERNAME.
  If the installer comes back up anyway: run  boot-installed , or pick the disk in
  your PC's boot menu (usually F12 / F8 / Esc while it starts).
  Install log: /var/log/arch-install.log

EOF
    default=r
fi
if [[ "${ASSUME_YES:-no}" != yes ]]; then
    read -rp "Enter = $([[ $default == p ]] && echo 'power off' || echo 'reboot'), r = reboot, p = power off, q = stay here: " next </dev/tty || next=q
    case "${next:-$default}" in
        p|P) poweroff ;;
        q|Q) ;;
        *) reboot ;;
    esac
fi
