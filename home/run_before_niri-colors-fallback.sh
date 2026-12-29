#!/usr/bin/env bash
# niri's config.kdl includes ~/.cache/wal/niri-colors.kdl. Make sure it exists
# (fresh machine / cleared cache) so niri doesn't fail to load its config.
f="$HOME/.cache/wal/niri-colors.kdl"
# rofi imports ~/.cache/wal/rofi-contrast.rasi (written by ~/scripts/rofi-contrast.py after wal runs);
# make sure it exists so rofi never fails on a missing @import.
r="$HOME/.cache/wal/rofi-contrast.rasi"
[ -e "$r" ] || { mkdir -p "$(dirname "$r")"; printf '* {\n}\n' > "$r"; }
[ -e "$f" ] && exit 0
mkdir -p "$(dirname "$f")"
c=$(sed -n 4p "$HOME/.cache/wal/colors" 2>/dev/null); c=${c:-#7fc8ff}
printf 'layout {\n    focus-ring {\n        active-color "%s"\n    }\n    insert-hint {\n        color "%s80"\n    }\n}\n' "$c" "$c" > "$f"
