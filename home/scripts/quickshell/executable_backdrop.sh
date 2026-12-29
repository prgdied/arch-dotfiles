#!/usr/bin/env bash
# Show the niri overview backdrop with a second awww instance (`awww-daemon --namespace backdrop`,
# started by niri; layer-rule "awww-daemonbackdrop" puts it in the overview backdrop).
#
# The image is the backdrop picked in skwd-wall (niri.backdrop in ~/.config/skwd-wall-v2/config.json,
# also used by the lock screen). Without one, the current wallpaper is used.
# awww caches the image and redraws it by itself when a monitor reconnects. Runs at login (niri)
# and after every wallpaper skwd applies (select-wallpaper.sh hook), so a backdrop picked in skwd
# shows up with the next wallpaper change; skips when the backdrop already shows the right image.
# (skwd's own overview backdrop is switched off: niri.overviewBackdrop = false)

# Umbriel has no backdrop (its overview shows the wallpaper)
[[ ${XDG_CURRENT_DESKTOP,,} == umbriel ]] && exit 0

CONF=~/.config/skwd-wall-v2/config.json

for _ in $(seq 50); do awww query -n backdrop >/dev/null 2>&1 && break; sleep 0.1; done

file=$(python3 -I - "$CONF" <<'EOF' 2>/dev/null
import json, os, sys
n = json.load(open(sys.argv[1])).get("niri") or {}
f = n.get("backdrop") or ""
if not n.get("backdropFollowWallpaper") and os.path.isfile(f):
    print(f)
EOF
)
# no backdrop picked: use the wallpaper the main awww instance shows on the first output
[[ -z $file ]] && file=$(awww query 2>/dev/null | sed -n 's/.*currently displaying: image: //p' | head -n1)
[[ -f $file ]] || { echo "backdrop.sh: no image to show" >&2; exit 0; }

# already showing it on every output: nothing to do
cur=$(awww query -n backdrop 2>/dev/null)
[[ -n $cur ]] && ! grep -v -F -q "image: $file" <<< "$cur" && exit 0
exec awww img -n backdrop --transition-type none "$file"
