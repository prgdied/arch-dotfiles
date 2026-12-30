#!/usr/bin/env bash
# Build bootable installer ISOs.
#
#   sudo install/build-iso.sh [offline|online|both] ...
#   sudo install/build-iso.sh offline OFFLINE_REPO_DIR [OUT_DIR]   (default mode)
#   sudo install/build-iso.sh online  [OUT_DIR]
#   sudo install/build-iso.sh both    OFFLINE_REPO_DIR [OUT_DIR]
#
#   offline  arch-desktop-offline-DATE-x86_64.iso (~5 GB): every package on the stick, no network needed
#   online   arch-desktop-online-DATE-x86_64.iso (~1.5 GB): installs from the Arch mirrors + AUR,
#            needs internet during the install
#   both     one mkarchiso run, both ISOs
#
#   OFFLINE_REPO_DIR  output of install/build-offline-repo.sh (contains offline.db)
#   OUT_DIR           where the ISO goes (default: current directory); the temporary
#                     work dir (~6 GB) is created next to it
#
# Neither ISO downloads anything from GitHub: the dotfiles are cloned into the ISO.
#
# The ISO is the official Arch live ISO (archiso "releng" profile) plus:
#   /root/arch-niri-dotfiles   this repo (installer + dotfiles)
#   install-arch               runs install/install.sh, offline when the repo is present
#   /offline-repo              (offline ISO only; ISO root, outside the squashfs) every package
#                              the installer needs
# Needs: archiso, git, xorriso.
set -Eeuo pipefail

die() { printf '\e[1;31mERROR:\e[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\e[1;34m==>\e[0m %s\n' "$*"; }

[[ $EUID -eq 0 ]] || die "run with sudo (mkarchiso needs root)"
command -v mkarchiso >/dev/null || die "archiso is not installed: pacman -S archiso"
command -v xorriso >/dev/null || die "xorriso is not installed: pacman -S libisoburn"

usage="usage: sudo build-iso.sh [offline] OFFLINE_REPO_DIR [OUT_DIR] | online [OUT_DIR] | both OFFLINE_REPO_DIR [OUT_DIR]"
MODE=offline
case "${1:-}" in
    offline|online|both) MODE=$1; shift ;;
    -h|--help|"") echo "$usage"; exit 0 ;;
esac
REPO=
if [[ $MODE != online ]]; then
    REPO=$(realpath "${1:?$usage}"); shift
fi
OUT=$(realpath -m "${1:-.}")
DOTFILES=$(git -C "$(dirname "$(realpath "${BASH_SOURCE[0]}")")" rev-parse --show-toplevel)
# Only the public export belongs on a shareable ISO: refuse the private repo.
if [[ -e "$DOTFILES/server" || -e "$DOTFILES/install/export-public.sh" ]] && [[ "${ALLOW_PRIVATE:-0}" != 1 ]]; then
    die "$DOTFILES looks like the PRIVATE repo. Run build-iso.sh from the public export (install/export-public.sh)."
fi
[[ -z $REPO || -f "$REPO/offline.db" ]] || die "$REPO has no offline.db (run install/build-offline-repo.sh first)"
mkdir -p "$OUT"
WORK=$(mktemp -d "$OUT/.archiso-work.XXXX")
trap 'rm -rf "$WORK"' EXIT
owner="${SUDO_UID:-0}:${SUDO_GID:-0}"
stamp=$(date +%Y.%m.%d)

info "Preparing profile (releng + installer)"
cp -r /usr/share/archiso/configs/releng "$WORK/profile"
P="$WORK/profile"
sed -i -e 's/^iso_name=.*/iso_name="arch-desktop"/' \
       -e "s/^iso_label=.*/iso_label=\"ARCH_DESKTOP_$(date +%Y%m)\"/" \
       -e 's/^iso_application=.*/iso_application="Arch Linux desktop installer"/' "$P/profiledef.sh"
sed -i 's|^file_permissions=(|file_permissions=(\n  ["/usr/local/bin/install-arch"]="0:0:755"\n  ["/usr/local/bin/boot-installed"]="0:0:755"\n  ["/usr/local/bin/arch-desktop-ssh-pass"]="0:0:755"\n  ["/usr/local/bin/ssh-info"]="0:0:755"|' "$P/profiledef.sh"
echo kexec-tools >> "$P/packages.x86_64"   # for boot-installed
# Booted from USB with enough free RAM, archiso copies itself to RAM and unmounts the stick: the offline packages were
# gone and the installer asked for internet (2026-12-30; never happens from a virtual CD). Keep the stick mounted.
sed -i 's/archisobasedir=%INSTALL_DIR%/& copytoram=n/' "$P"/efiboot/loader/entries/*.conf "$P"/grub/*.cfg "$P"/syslinux/archiso_sys-linux.cfg
grep -q copytoram=n "$P/efiboot/loader/entries/01-archiso-linux.conf" || die "couldn't turn off copy-to-RAM (archiso's boot entries changed?)"

# dotfiles + installer (a real git clone: chezmoi init clones it into the new system)
git clone -q --no-hardlinks "$DOTFILES" "$P/airootfs/root/arch-niri-dotfiles"

install -Dm755 /dev/stdin "$P/airootfs/usr/local/bin/install-arch" <<'EOF'
#!/usr/bin/env bash
# Arch desktop installer. Uses the package repo on the boot media when present (no network needed).
repo=/run/archiso/bootmnt/offline-repo
[[ -f $repo/offline.db ]] && export OFFLINE_REPO=$repo
export DOTFILES_REPO=/root/arch-niri-dotfiles
exec bash /root/arch-niri-dotfiles/install/install.sh "$@"
EOF
ln -s install-arch "$P/airootfs/usr/local/bin/install-niri"   # its name until 2026-12
# boot-installed: start an already installed system from the live ISO; login hint when one exists
install -Dm755 "$DOTFILES/install/iso/boot-installed" "$P/airootfs/usr/local/bin/boot-installed"
install -Dm644 "$DOTFILES/install/iso/installed-check.sh" "$P/airootfs/etc/profile.d/zz-arch-desktop-installed.sh"
# SSH install: the live system's sshd (enabled by archiso) gets a random root password at every boot,
# shown on the console with this machine's address, so the install can be run from another computer
# (`ssh root@<ip>`, then install-arch). `ssh-info` prints it again (e.g. after connecting to Wi-Fi).
install -Dm755 /dev/stdin "$P/airootfs/usr/local/bin/arch-desktop-ssh-pass" <<'EOF2'
#!/usr/bin/env bash
# boot: random root password for SSH (no 0/o/1/l/i), kept in /run for ssh-info
pw=$(tr -dc 'abcdefghjkmnpqrstuvwxyz23456789' </dev/urandom | head -c 12 | sed 's/..../&-/g; s/-$//')
printf 'root:%s\n' "$pw" | chpasswd
install -Dm600 /dev/null /run/arch-desktop/ssh-pass; printf '%s\n' "$pw" > /run/arch-desktop/ssh-pass
EOF2
install -Dm644 /dev/stdin "$P/airootfs/etc/systemd/system/arch-desktop-ssh-pass.service" <<'EOF2'
[Unit]
Description=Random root password for installing over SSH
Before=sshd.service getty@tty1.service
[Service]
Type=oneshot
ExecStart=/usr/local/bin/arch-desktop-ssh-pass
[Install]
WantedBy=multi-user.target
EOF2
ln -sf /etc/systemd/system/arch-desktop-ssh-pass.service "$P/airootfs/etc/systemd/system/multi-user.target.wants/arch-desktop-ssh-pass.service"
install -Dm755 /dev/stdin "$P/airootfs/usr/local/bin/ssh-info" <<'EOF2'
#!/usr/bin/env bash
# how to reach this live system over SSH
pw=$(cat /run/arch-desktop/ssh-pass 2>/dev/null)
ips=$(ip -4 -o addr show scope global 2>/dev/null | awk '{sub(/\/.*/,"",$4); print $4}')
if [[ -z $pw ]]; then echo "  SSH: no password set (arch-desktop-ssh-pass.service didn't run)"; exit 0; fi
if [[ -z $ips ]]; then
    printf '  Install from another computer: connect to the internet, then type  \e[1mssh-info\e[0m\n\n'
else
    printf '  Or install from another computer on this network:\n'
    for ip in $ips; do printf '      \e[1mssh root@%s\e[0m\n' "$ip"; done
    printf '      password  \e[1m%s\e[0m   then type  \e[1minstall-arch\e[0m\n\n' "$pw"
fi
EOF2
# Login message: just the banner and what to type (archiso's stock motd points at the Arch
# install guide, which is the wrong path for this ISO). Offline or online depending on whether the
# repo is on the boot media (both ISOs share one squashfs).
: > "$P/airootfs/etc/motd"
install -Dm644 /dev/stdin "$P/airootfs/etc/profile.d/zz-arch-desktop-motd.sh" <<'EOF'
if [[ $- == *i* && -z ${ARCH_DESKTOP_MOTD:-} ]]; then
    export ARCH_DESKTOP_MOTD=1
    [ -f /root/arch-niri-dotfiles/install/banner.sh ] && bash /root/arch-niri-dotfiles/install/banner.sh
    printf '  To install, type:  \e[1minstall-arch\e[0m\n\n'
    printf '  It asks a few questions first and changes nothing until you confirm.\n'
    printf '  \e[1;33mThe disk you pick can be erased\e[0m; if another system is on it, you are asked whether to keep it.\n'
    if [[ -f /run/archiso/bootmnt/offline-repo/offline.db ]]; then
        printf '  Everything is on this USB stick: no internet needed.\n\n'
    else
        printf '  \e[1mConnect to the internet first.\e[0m Ethernet works by itself; for Wi-Fi run\n'
        printf '  iwctl  then  station wlan0 connect "Network name"  then  exit.\n\n'
    fi
    # wait a few seconds for DHCP (Ethernet) so the address is there on first login
    for _ in 1 2 3 4 5 6; do ip -4 -o addr show scope global | grep -q . && break; sleep 1; done
    command -v ssh-info >/dev/null && ssh-info
fi
EOF

info "Building the live ISO (mkarchiso)"
mkarchiso -w "$WORK/work" -o "$WORK/base" "$P" >"$WORK/mkarchiso.log" 2>&1 \
    || { tail -30 "$WORK/mkarchiso.log"; die "mkarchiso failed (log above)"; }
base=$(ls "$WORK"/base/*.iso)

finish() {   # checksum + ownership + summary
    local iso=$1
    chown "$owner" "$iso"
    ( cd "$OUT" && sha256sum "$(basename "$iso")" > "$(basename "$iso").sha256" && chown "$owner" "$(basename "$iso").sha256" )
    info "Done: $iso ($(du -h "$iso" | cut -f1))"
    built+=("$iso")
}
built=()

if [[ $MODE == online || $MODE == both ]]; then
    iso="$OUT/arch-desktop-online-$stamp-x86_64.iso"
    rm -f "$iso" "$iso.sha256"
    cp "$base" "$iso"
    finish "$iso"
fi

if [[ $MODE == offline || $MODE == both ]]; then
    info "Adding the offline package repo ($(du -sh "$REPO" | cut -f1)) to the ISO"
    iso="$OUT/arch-desktop-offline-$stamp-x86_64.iso"
    rm -f "$iso" "$iso.sha256"
    xorriso -indev "$base" -outdev "$iso" -map "$REPO" /offline-repo -boot_image any replay \
        >"$WORK/xorriso.log" 2>&1 || { tail -20 "$WORK/xorriso.log"; die "xorriso failed"; }
    finish "$iso"
fi

for iso in "${built[@]}"; do
    echo "Write to a USB stick (erases it):  sudo dd if=$iso of=/dev/sdX bs=4M oflag=direct status=progress"
done
