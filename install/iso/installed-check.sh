# /etc/profile.d: point out an existing install when the installer is booted again
if [ "$(tty)" = /dev/tty1 ]; then
    _root=$(blkid -t PARTLABEL=root -o device 2>/dev/null | head -1)
    if [ -n "$_root" ]; then
        printf '\n  \033[1;33mYour Arch system is already installed on %s.\033[0m\n' "$_root"
        printf '  To start it:  run \033[1mboot-installed\033[0m   (or remove the USB stick / eject the ISO and reboot)\n'
        printf '  install-arch would ERASE that disk and install again (or use its free space, if it has some).\n\n'
    fi
    unset _root
fi
