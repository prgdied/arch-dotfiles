# shellcheck shell=bash disable=SC2154,SC2034
# Reinstall the system and keep /home (INSTALL_MODE=home). Sourced by install.sh, uses its helpers and variables.
#
# The rules, so that nobody loses files with this:
#   - The partition table is never written. Only the old root and boot partitions are formatted.
#   - Until "type the disk name" everything is opened read-only. Every reason to stop is checked before anything is erased:
#     /home opens, its file system is healthy, has room, and the disk password works for it.
#   - While the old system is erased, the kernel itself refuses writes to the /home partition (blockdev --setro).
#   - What lies outside /home and goes away is listed first.
#   - At the end every file that was in /home before is looked up again.
OLD=/tmp/old-system           # saved from the old system: settings, package list, Wi-Fi networks
KH=/tmp/kh                    # where the old partitions are looked at

kh_close() {
    umount -R $KH/root 2>/dev/null || true; umount $KH/top 2>/dev/null || true; umount $KH/home 2>/dev/null || true
    cryptsetup close old-root 2>/dev/null || true; cryptsetup close old-home 2>/dev/null || true
}
ro_mount() {   # ro_mount DEV DIR [btrfs options]: without replaying a journal, so nothing is written
    local o=ro,noload t; t=$(blkid -o value -s TYPE "$1"); [[ $t == btrfs ]] && o=ro,rescue=nologreplay${3:+,$3}
    mkdir -p "$2"; mount -o "$o" "$1" "$2" 2>/dev/null
}
stop() { kh_close; die "$* Nothing was erased, your files are as they were."; }

keep_home_look() {
    local pw dev_h=$old_home dev_r=$old_root opened=no preset=${LUKS_PASSWORD:+yes} d count size free look=no
    kh_close; rm -rf /tmp/old-system; mkdir -m700 $OLD; old_encrypted=no old_host="" home_pw_ok=yes
    findmnt -rn -S "$old_home" >/dev/null && stop "$old_home is in use."
    if [[ $(blkid -o value -s TYPE "$old_home") == crypto_LUKS ]]; then
        old_encrypted=yes
        echo; info "Your files are on an encrypted disk. Its password (or recovery key) is needed to keep them."
        while :; do
            pw=${LUKS_PASSWORD:-}
            [[ -n $pw ]] || { read -rsp "Disk password: " pw </dev/tty; echo; }
            dev_r=""
            printf '%s' "$pw" | cryptsetup open --key-file=- --readonly "$old_root" old-root 2>/dev/null && dev_r=/dev/mapper/old-root
            if printf '%s' "$pw" | cryptsetup open --key-file=- --readonly "$old_home" old-home 2>/dev/null; then opened=yes
            elif [[ -n $dev_r ]] && ro_mount "$dev_r" $KH/root subvol=@; then
                # it opens the old system only (recovery key, or the password was changed there): that has /home's key file
                if [[ -s $KH/root/etc/cryptsetup-keys.d/home.key ]] \
                   && cryptsetup open --key-file=$KH/root/etc/cryptsetup-keys.d/home.key --readonly "$old_home" old-home 2>/dev/null; then
                    install -m600 $KH/root/etc/cryptsetup-keys.d/home.key $OLD/home.key; opened=yes home_pw_ok=no
                fi
                umount $KH/root
            fi
            [[ $opened == yes ]] && break
            cryptsetup close old-root 2>/dev/null || true
            [[ -n $preset ]] && stop "The disk password doesn't open /home ($old_home)."
            warn "That doesn't open it. Try again (Ctrl-C = stop, nothing was changed)."
        done
        dev_h=/dev/mapper/old-home LUKS_PASSWORD=$pw
        if [[ $pw =~ ^([a-z]{8}-){7}[a-z]{8}$ ]]; then
            info "That was the recovery key. Choose a disk password for the new system."
            [[ -s $OLD/home.key ]] || ( umask 077; printf '%s' "$pw" > $OLD/home.key )
            LUKS_PASSWORD="" home_pw_ok=no; ask_password LUKS_PASSWORD "New disk password"
        fi
    fi
    ro_mount "$dev_h" $KH/home || stop "/home ($old_home) can't be opened: it may be damaged. Look at it with a live system first."
    free=$(( $(df -B1 --output=avail $KH/home | tail -n1) / 1024**3 ))
    (( free >= 3 )) || stop "/home is almost full (${free} GiB free, 3 needed). Make some room first."
    # people's folders: "name uid gid"
    mapfile -t old_users < <(find $KH/home -mindepth 1 -maxdepth 1 -type d -uid +999 -uid -60000 -printf '%f\t%U\t%G\n' | sort)
    count=$(find $KH/home -xdev ! -type d -printf x 2>/dev/null | wc -c)
    size=$(df -h --output=used $KH/home | tail -n1 | tr -d ' ')
    old_chezmoi=" "
    for d in "${old_users[@]}"; do d=${d%%$'\t'*}; [[ -d $KH/home/$d/.local/share/chezmoi ]] && old_chezmoi+="$d "; done
    umount $KH/home; [[ $old_encrypted == yes ]] && cryptsetup close old-home

    printf '\n  %sInstalling again and keeping your files: please read%s\n\n' "$c_warn" "$c_off"
    printf '  %sStays:%s  /home on %s: %s files, %s, folders: %s\n' "$c_ok" "$c_off" "$old_home" "$count" "$size" \
        "$(printf '%s\n' "${old_users[@]}" | cut -f1 | paste -sd' ')"
    printf '  %sErased:%s the old system on %s: programs, system settings, and everything else outside /home.\n' "$c_err" "$c_off" "$old_root"
    [[ -n $dev_r ]] && ro_mount "$dev_r" $KH/root subvol=@ && look=yes
    if [[ $look == yes ]]; then
        old_host=$(cat $KH/root/etc/hostname 2>/dev/null | tr -cd 'a-zA-Z0-9.-' || true)
        # saved into /home later: settings (without the keys of this install), program lists; Wi-Fi networks for the new system
        [[ -f $KH/root/etc/fstab ]] && tar -C $KH/root --zstd --exclude=etc/secureboot --exclude=etc/cryptsetup-keys.d --exclude=etc/pacman.d/gnupg \
            -cf $OLD/etc.tar.zst etc usr/local/bin 2>/dev/null || true
        pacman -Qqe --dbpath $KH/root/var/lib/pacman > $OLD/programs.txt 2>/dev/null || true
        cp -r $KH/root/etc/NetworkManager/system-connections $OLD/wifi 2>/dev/null || true
        keep_home_outside "$dev_r"
    else
        warn "The old system can't be opened, so this can't check it for files outside /home."
    fi
    kh_close
    printf '\n  Your files are not touched, but no program can promise that for a failing disk: %shave a backup%s of what matters.\n' "$c_warn" "$c_off"
    printf '  Laptop or tablet: plug in the charger.\n\n'
    if [[ $mode_preset != yes ]]; then
        ask_yn free_ok "Continue? y/n" "n"
        [[ $free_ok == yes ]] || stop "Stopped."
    fi

    # the boot partition: is it shared with another system?
    if [[ $(lsblk -no PARTLABEL "$old_boot") == arch-boot ]]; then INSTALL_MODE=free boot_kind=xbootldr
    else
        boot_kind=esp INSTALL_MODE=wipe
        [[ $(lsblk -lno TYPE "$DISK" | grep -c '^part') == 3 ]] || INSTALL_MODE=free
        if mkdir -p $KH/boot && mount -o ro "$old_boot" $KH/boot 2>/dev/null; then
            if find $KH/boot -mindepth 2 -maxdepth 2 -ipath '*/EFI/*' -type d -printf '%f\n' | grep -qvixE 'boot|linux|systemd|arch-shim'; then INSTALL_MODE=free; fi
            umount $KH/boot
        else INSTALL_MODE=free; fi
    fi
}
keep_home_outside() {   # list what people may have put outside /home
    local dev=$1 d n s shown=0 list=()
    for d in $KH/root/*; do
        case ${d##*/} in bin|boot|dev|efi|etc|home|lib|lib64|lost+found|mnt|media|opt|proc|root|run|sbin|srv|swap|swapfile|sys|tmp|usr|var) ;; *) list+=("$d") ;; esac
    done
    for d in root srv mnt media var/lib/libvirt/images var/lib/docker/volumes var/lib/machines var/www; do list+=("$KH/root/$d"); done
    if [[ $(blkid -o value -s TYPE "$dev") == btrfs ]] && ro_mount "$dev" $KH/top subvolid=5; then
        list+=("$KH/top/@vms" "$KH/top/@docker/volumes"); for d in $KH/top/@kept-*; do list+=("$d"); done
    fi
    for d in "${list[@]}"; do
        [[ -e $d ]] || continue
        s=$(du -sk "$d" 2>/dev/null | cut -f1); (( ${s:-0} >= 100 )) || continue
        if (( ! shown )); then printf '          These look like files of yours. %sThey are NOT in /home, so they go too:%s\n' "$c_warn" "$c_off"; fi
        n=${d#"$KH/root"}; n=${n#"$KH/top"}
        case $n in /@vms) n=/var/lib/libvirt/images ;; /@docker/volumes) n=/var/lib/docker/volumes ;; esac
        printf '            %-32s %6s MiB\n' "$n" $(( (s + 1023) / 1024 )); shown=1
    done
    if (( shown )); then printf '          Need any of it? Answer n, start the old system and copy it to /home first.\n'; fi
    umount $KH/top 2>/dev/null || true
}
keep_home_user() {   # the account: same name = same files
    local names def=""; names=$(printf '%s\n' "${old_users[@]}" | cut -f1 | paste -sd' ')
    if (( ${#old_users[@]} == 1 )); then
        def=$names; info "Press Enter for the same username, so your files are yours again."
    elif [[ -n $names ]]; then info "Folders in /home: $names. Use the same username to get yours back."; fi
    while :; do
        ask_until USERNAME "Username" "$def" '[[ $REPLY =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]' \
            "lowercase letters, digits, - and _ (start with a letter)"
        [[ " $names " == *" $USERNAME "* || -z $names || ${ASSUME_YES:-no} == yes || $mode_preset == yes ]] && break
        same_ok=""; ask_yn same_ok "\"$USERNAME\" is a new name: it starts with an empty folder, the old one stays as it is. Is that right? y/n" "n"
        [[ $same_ok == yes ]] && break
        USERNAME=""
    done
    if [[ $old_chezmoi != *" $USERNAME "* ]]; then KEEP_SETTINGS=no
    elif [[ -z ${KEEP_SETTINGS:-} && ${ASSUME_YES:-no} != yes ]]; then
        printf '\n  Your desktop settings (bar, keys, colors, terminal, ...) are in /home too.\n'
        printf '    y) keep them exactly as they are\n'
        printf '    n) start with fresh ones; the old ones are saved in your home folder. Pick this if the desktop was broken.\n'
        printf '  Your documents, browser, games and so on stay either way.\n\n'
    fi
    ask_yn KEEP_SETTINGS "Keep your desktop settings? y/n" "y"
}

keep_home_partitions() {
    local rc=0 d kh_dev
    P_BOOT=$old_boot P_ROOT=$old_root P_HOME=$old_home
    [[ $P_ROOT != "$P_HOME" && $P_BOOT != "$P_HOME" && -b $P_ROOT && -b $P_BOOT && -b $P_HOME ]] || stop "Internal check failed (partitions)."
    kh_close
    for d in "$P_HOME" "$P_ROOT" "$P_BOOT"; do
        [[ -z $(lsblk -nro MOUNTPOINTS "$d" | tr -d '\n ') ]] || stop "$d is in use."
        [[ $(lsblk -nro NAME "$d" | wc -l) == 1 ]] || stop "$d is in use (open encryption)."
    done
    kh_table=$(sfdisk -d "$DISK") kh_uuid=$(blkid -p -s UUID -o value "$P_HOME")
    info "Checking /home before anything is erased"
    blockdev --setrw "$P_HOME"        # still protected after an earlier run that stopped
    kh_dev=$P_HOME
    if [[ $old_encrypted == yes ]]; then
        home_key=$(mktemp); chmod 600 "$home_key"; head -c 64 /dev/urandom > "$home_key"
        # a key file for the new system, next to the password that opens it already
        if [[ -s $OLD/home.key ]]; then cryptsetup luksAddKey --key-file=$OLD/home.key "$P_HOME" "$home_key" || stop "Couldn't add a key to /home."
        else printf '%s' "$LUKS_PASSWORD" | cryptsetup luksAddKey --key-file=- "$P_HOME" "$home_key" || stop "Couldn't add a key to /home."; fi
        if [[ $home_pw_ok == no ]]; then
            printf '%s' "$LUKS_PASSWORD" | cryptsetup luksAddKey --key-file="$home_key" "$P_HOME" - || stop "Couldn't add the password to /home."
        fi
        printf '%s' "$LUKS_PASSWORD" | cryptsetup open --test-passphrase --key-file=- "$P_HOME" || stop "The disk password doesn't open /home."
        cryptsetup open --key-file="$home_key" "$P_HOME" home || stop "The new key doesn't open /home."
        kh_dev=/dev/mapper/home
    fi
    e2fsck -f -p "$kh_dev" || rc=$?
    if (( rc > 1 )); then
        [[ $old_encrypted == yes ]] && cryptsetup close home
        stop "/home has errors that need a look first: run e2fsck -f on it. The old system is still there."
    fi
    # what is in it now, to compare at the end
    ro_mount "$kh_dev" $KH/home || stop "Can't read /home."
    find $KH/home -xdev ! -type d -printf '%P\0' | zstd -q -1 -f -o $OLD/files.zst || stop "Can't read all of /home."
    umount $KH/home; [[ $old_encrypted == yes ]] && cryptsetup close home
    sync; blockdev --setro "$P_HOME"
    [[ $(blockdev --getro "$P_HOME") == 1 ]] || stop "Can't write-protect /home."

    info "Erasing the old system ($P_ROOT, $P_BOOT)"
    wipefs -aq "$P_ROOT"
    if [[ $boot_kind == xbootldr ]]; then
        P_EFI=$existing_esp BOOT_MNT=/efi
        wipefs -aq "$P_BOOT"; mkfs.fat -F32 -n BOOT "$P_BOOT" >/dev/null
    else
        P_EFI=$P_BOOT
        if [[ $INSTALL_MODE == wipe ]]; then wipefs -aq "$P_EFI"; mkfs.fat -F32 -n EFI "$P_EFI" >/dev/null
        else       # another system starts from here too: take out only the files an earlier install put there
            mkdir -p $KH/boot; mount "$P_EFI" $KH/boot
            rm -f /tmp/kh/boot/vmlinuz-linux* /tmp/kh/boot/initramfs-linux* /tmp/kh/boot/amd-ucode.img /tmp/kh/boot/intel-ucode.img
            rm -f /tmp/kh/boot/loader/entries/arch*.conf /tmp/kh/boot/EFI/Linux/arch*.efi /tmp/kh/boot/EFI/arch-shim/*.efi
            umount $KH/boot
        fi
    fi
    if [[ $SECURE_BOOT != yes ]]; then      # an earlier install's entry would point to nothing now
        for d in $(efibootmgr 2>/dev/null | grep -i "$(blkid -s PARTUUID -o value "$P_EFI")" | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\).* Arch Linux (shim).*/\1/p'); do
            efibootmgr -q -b "$d" -B || true
        done
    fi
}
keep_home_open() {
    [[ $(sfdisk -d "$DISK") == "$kh_table" && $(blkid -p -s UUID -o value "$P_HOME") == "$kh_uuid" ]] \
        || die "the partitions changed unexpectedly; stopped. /home was not written to."
    blockdev --setrw "$P_HOME"
    if [[ $old_encrypted == yes ]]; then cryptsetup open --key-file="$home_key" "$P_HOME" home; DEV_HOME=/dev/mapper/home; fi
}
keep_home_save() {   # what was saved from the old system goes into /home right away: it exists nowhere else any more
    local m h=$MNT/home/$USERNAME
    old_dir="old-system-$(date +%Y-%m-%d)"; while [[ -e $h/$old_dir ]]; do old_dir+=b; done
    mkdir -m700 "$h/$old_dir"
    for m in etc.tar.zst programs.txt; do if [[ -s $OLD/$m ]]; then install -m600 "$OLD/$m" "$h/$old_dir/$m"; fi; done
    if [[ -f $h/DISK-ENCRYPTION.txt ]]; then mv "$h/DISK-ENCRYPTION.txt" "$h/$old_dir/DISK-ENCRYPTION-old.txt"; fi
    chown -R --reference="$h" "$h/$old_dir"
}
keep_home_useradd() {
    local u g m h=$MNT/home/$USERNAME
    if [[ -d $h ]]; then
        read -r u g < <(stat -c '%u %g' "$h")
        (( u >= 1000 && g >= 100 )) || die "/home/$USERNAME belongs to the system (user $u): pick another username. Your files are as they were."
        in_chroot "getent group $g" >/dev/null || in_chroot "groupadd -g $g $USERNAME"
        in_chroot "useradd -M -u $u -g $g -G $groups -s /bin/zsh $USERNAME"
    else        # a new name: a number nobody's files have
        m=$(printf '%s\n' "${old_users[@]}" | cut -f2 | sort -n | tail -n1)
        in_chroot "useradd -m -u $(( ${m:-999} + 1 )) -G $groups -s /bin/zsh $USERNAME"
    fi
    [[ -n ${old_dir:-} ]] || keep_home_save
    if compgen -G "$OLD/wifi/*" >/dev/null; then
        install -d -m700 "$MNT/etc/NetworkManager/system-connections"
        install -m600 $OLD/wifi/* "$MNT/etc/NetworkManager/system-connections/"
    fi
    in_chroot "chown -R $USERNAME: /home/$USERNAME/$old_dir"
}
# Fresh settings: what they replace is copied to old-system-DATE/settings first.
keep_home_move_dotfiles() {   # before chezmoi init
    as_user "for d in .local/share/chezmoi .config/chezmoi; do
        if [ -e \$d ]; then mkdir -p ~/$old_dir/settings/\$(dirname \$d) && mv \$d ~/$old_dir/settings/\$d || exit 1; fi; done; mkdir -p ~/$old_dir/settings"
}
keep_home_copy_managed() {    # between chezmoi init and apply. status also has the files the dotfiles want gone
    as_user "{ chezmoi managed --include=files,symlinks; chezmoi status --exclude=scripts | cut -c4-
            printf '%s\n' .config/lock-screen/image .cache/skwd-wall-v2 .cache/wal; } | sort -u | while IFS= read -r f; do
        if [ -e \"\$f\" ] || [ -L \"\$f\" ]; then cp -a --parents -- \"\$f\" ~/$old_dir/settings/ || exit 1; fi; done"
}
keep_home_verify() {   # every file from before must still be there (or in old-system-DATE/settings)
    local n out=$OLD/missing.txt
    n=$(zstd -dcq $OLD/files.zst | python3 -I -c '
import os, sys
root, moved = sys.argv[1].encode(), sys.argv[2].encode()
user = moved.split(b"/")[0]; total = missing = 0; buf = b""
with open(sys.argv[3], "wb") as out:
    while True:
        chunk = sys.stdin.buffer.read(1 << 20)
        buf += chunk; parts = buf.split(b"\0"); buf = parts.pop()
        for p in parts:
            total += 1
            if os.path.lexists(root + b"/" + p): continue
            rel = p[len(user) + 1:] if p.startswith(user + b"/") else p
            if rel == b"DISK-ENCRYPTION.txt" or os.path.lexists(root + b"/" + moved + b"/settings/" + rel): continue
            missing += 1; out.write(p + b"\n")
        if not chunk: break
print(total, missing)' "$MNT/home" "$USERNAME/$old_dir" $out) || { kh_result="(the files in /home could not be compared)"; warn "$kh_result"; return 0; }
    if [[ ${n#* } == 0 ]]; then
        kh_result="All ${n% *} files that were in /home are still there."; info "$kh_result"
    else
        kh_result="${n#* } of ${n% *} files in /home are not there any more: the list is in ~/$old_dir/missing.txt"; warn "$kh_result"
        install -m600 $out "$MNT/home/$USERNAME/$old_dir/missing.txt"; in_chroot "chown $USERNAME: /home/$USERNAME/$old_dir/missing.txt"
    fi
}
