#!/bin/sh
# Copy the lock screen's background (skwd's niri overview backdrop, else the current
# wallpaper) into the niri-lock SDDM theme. The login screen runs as the sddm user and
# can't read your home folder, so it needs its own copy. Run again after changing it.
set -eu
THEME=/usr/share/sddm/themes/niri-lock
img=$(python3 -I - "$HOME" <<'PY'
import json, os, sys
home = sys.argv[1]
try:
    n = json.load(open(f"{home}/.config/skwd-wall-v2/config.json")).get("niri", {})
    if not n.get("backdropFollowWallpaper") and n.get("backdrop"):   # same rule as Lock.qml
        print(n["backdrop"]); sys.exit()
except Exception:
    pass
try: print(open(f"{home}/.cache/wal/wal").read().strip())
except Exception: pass
PY
)
[ -n "$img" ] && [ -f "$img" ] || { echo "No backdrop or wallpaper found."; exit 1; }
[ -d "$THEME" ] || { echo "$THEME is not installed."; exit 1; }
sudo install -m 644 "$img" "$THEME/background"
echo "Login screen background: $img"
