#!/bin/sh
# Copy the lock screen's picture into the niri-lock SDDM theme (or remove it when the lock screen is black), and the
# wrong-password message into its theme.conf.user.
# The login screen runs as the sddm user and can't read your home folder, so it needs its own copy.
# rofi "Lock Screen Image" runs this; by hand only after changing the wallpaper the lock screen follows.
set -eu
THEME=/usr/share/sddm/themes/niri-lock
[ -d "$THEME" ] || { echo "$THEME is not installed."; exit 1; }
img=$(python3 -I - "$HOME" <<'PY'
import json, os, sys
home = sys.argv[1]
def read(p):
    try: return open(f"{home}/{p}").read().strip()
    except OSError: return ""
# same rule as Lock.qml
s = read(".config/lock-screen/image")
if s and s != "wallpaper":
    print(s); sys.exit()
if not s:
    try:
        n = json.loads(read(".config/skwd-wall-v2/config.json")).get("niri", {})
        if not n.get("backdropFollowWallpaper") and n.get("backdrop"):
            print(n["backdrop"]); sys.exit()
    except ValueError: pass
print(read(".cache/wal/wal"))
PY
)
# quoted for Qt's ini reader; no message = the theme's own
msg=$(sed 's/[\\"]/\\&/g' "${XDG_CONFIG_HOME:-$HOME/.config}/lock-screen/message" 2>/dev/null || true)
if [ -n "$msg" ]; then printf '[General]\nfailText="%s"\n' "$msg" | sudo install -m 644 /dev/stdin "$THEME/theme.conf.user"
elif [ -e "$THEME/theme.conf.user" ]; then sudo rm -f "$THEME/theme.conf.user"; fi
if [ "$img" = black ]; then
    sudo rm -f "$THEME/background"
    echo "Login screen background: black"
    exit
fi
[ -n "$img" ] && [ -f "$img" ] || { echo "No backdrop or wallpaper found."; exit 1; }
sudo install -m 644 "$img" "$THEME/background"
echo "Login screen background: $img"
