#!/usr/bin/env bash
# Screenshot made for touch / controller (the action sheet's Screenshot button): no key to press.
#   tap or click a screen = the whole screen, drag a box = that area, Esc / right click = cancel
# Waits until the sheet that started it has faded out, saves to ~/Pictures/Screenshots (same names
# as niri's own screenshots) and copies the image to the clipboard.
sleep "${1:-0.5}"
geom=$(slurp -o -d) || exit 0
dir=$HOME/Pictures/Screenshots
mkdir -p "$dir"
file="$dir/Screenshot from $(date '+%Y-%m-%d %H-%M-%S').png"
grim -g "$geom" "$file" || exit 1
wl-copy --type image/png < "$file"
notify-send -a Screenshot -i "$file" "Screenshot saved" "${file/#$HOME/\~} (also copied)"
