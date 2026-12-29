#!/usr/bin/env bash
# Screenshots in the Umbriel session (niri has its own): screenshot.sh region|screen|window
# Saved to ~/Pictures/Screenshots with niri's file names and copied to the clipboard.
dir=$HOME/Pictures/Screenshots; mkdir -p "$dir"
file="$dir/Screenshot from $(date '+%Y-%m-%d %H-%M-%S').png"
field() { umbriel "$1" --json | python3 -I -c 'import json,sys
d = json.load(sys.stdin)
if isinstance(d, list): d = next(o for o in d if o["focused"])
print(eval(sys.argv[1], {}, {"d": d}))' "$2"; }
case $1 in
    region) geom=$(slurp -d) || exit 0; grim -g "$geom" "$file" || exit 1 ;;
    screen) grim -o "$(field outputs 'd["name"]')" "$file" || exit 1 ;;
    window) grim -g "$(field focused-window '"%d,%d %dx%d" % (d["x"], d["y"], d["w"], d["h"])')" "$file" || exit 1 ;;
    *) echo "usage: $0 region|screen|window" >&2; exit 2 ;;
esac
wl-copy --type image/png < "$file"
notify-send -a Screenshot -i "$file" "Screenshot saved" "${file/#$HOME/\~} (also copied)"
