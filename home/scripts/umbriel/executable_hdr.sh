#!/usr/bin/env bash
# HDR on the focused monitor in the Umbriel session: hdr.sh toggle|on|auto|status
#   auto = what config.toml says (hdr = "auto": only for fullscreen HDR content); on = always (X11 games need this)
OUT=$(umbriel outputs --json | python3 -I -c 'import json,sys; print(next(o["name"] for o in json.load(sys.stdin) if o["focused"]))') || exit 1
key="output.$OUT.hdr"
now=$(umbriel config get "$key" 2>/dev/null) || now=auto   # not set for this monitor
case ${1:-toggle} in
    toggle) [[ $now == on ]] && want=auto || want=on ;;
    on|auto) want=$1 ;;
    status) echo "$now"; exec umbriel color ;;
    *) echo "usage: $0 toggle|on|auto|status" >&2; exit 2 ;;
esac
if [[ $want == auto ]]; then umbriel config unset "$key"; else umbriel config set "$key" "'$want'"; fi || exit 1
notify-send -a HDR "HDR: $want" "$OUT" 2>/dev/null
