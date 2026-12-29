#!/bin/sh
# Open an image in feh with the rest of its folder loaded, so ←/→ (or Space/BackSpace)
# flip through the other images (natural name order). Used by feh-dir.desktop, the
# default image viewer for double-clicks; plain `feh FILE` only ever loads that one file.
#   feh-open.sh FILE|file://URI      → that image, plus everything else in its folder
#   feh-open.sh FILE FILE …          → just those files (e.g. several selected in Dolphin)
[ $# -eq 0 ] && exec feh
decode() {  # file:///a%20b.png → /a b.png; anything else unchanged
    case $1 in
        file://*) python3 -c 'import sys,urllib.parse;print(urllib.parse.unquote(sys.argv[1][7:]),end="")' "$1" ;;
        *) printf '%s' "$1" ;;
    esac
}
if [ $# -gt 1 ]; then
    for a; do shift; set -- "$@" "$(decode "$a")"; done
    exec feh --sort filename --version-sort "$@"
fi
f=$(decode "$1")
[ -f "$f" ] || exec feh "$f"
dir=$(cd "$(dirname "$f")" && pwd -P)
# --start-at must match the list entry exactly, so build it the way feh lists the folder
exec feh --sort filename --version-sort --start-at "$dir/$(basename "$f")" "$dir"
