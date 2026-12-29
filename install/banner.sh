#!/usr/bin/env bash
# Installer banner: "ARCH" and a small moon (Umbriel is a moon of Uranus; fits niri just as well).
# Sourced by install.sh and the live ISO's login message; run directly to preview it.
# Colors: off-white letters (bright at the top, softer at the bottom) + a dim grey moon. True color;
# the Linux console maps it to its nearest colors, which stay white/grey so it looks the same there.
# Only characters that the Linux console's font has (box drawing, half blocks, the middle dot).

arch_banner() {
    local -a art=(
        ' █████╗ ██████╗  ██████╗██╗  ██╗        ▄▄██▀▀    ·'
        '██╔══██╗██╔══██╗██╔════╝██║  ██║      ▄███▀   ·'
        '███████║██████╔╝██║     ███████║      ████'
        '██╔══██║██╔══██╗██║     ██╔══██║      ████        ·'
        '██║  ██║██║  ██║╚██████╗██║  ██║      ▀███▄'
        '╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝        ▀▀██▄▄  ·'
    )
    # one color per row: #f5f5f0 (off-white) -> #c8ccd2 (soft grey-white)
    local -a rgb=('245;245;240' '236;237;235' '226;228;230' '216;219;224' '208;212;218' '200;204;210')
    local i
    if [[ ${NO_COLOR:-} || ! -t 1 ]]; then printf '\n'; printf '  %s\n' "${art[@]}"; printf '\n'; return 0; fi
    printf '\n'
    for i in "${!art[@]}"; do
        # letters in the row color, the moon dimmer so ARCH stays the focus
        printf '  \e[1;38;2;%sm%s\e[0;38;2;150;160;175m%s\e[0m\n' "${rgb[$i]}" "${art[$i]:0:32}" "${art[$i]:32}"
    done
    printf '\n'
}

# "if", not "&&": sourced under set -e, a false last line would make "source" fail
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then arch_banner; fi
