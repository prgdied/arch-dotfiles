#!/usr/bin/env bash

WALL_DIR="$HOME/Pictures/Wallpapers"
# Wallpapers are drawn by awww (the only backend in use; the swww/swaybg/feh/hyprpaper/mpvpaper/
# wallutils branches were dropped 2026-12-07). Wipe each output awww knows about.
apply_wallpaper() {
    local path="$1"
    local transition="${2:-wipe}"
    local outputs
    outputs=$(awww query 2>/dev/null | grep -oP '^: \K[^:]+' | tr -d ' ')

    if [ -z "$outputs" ]; then
        awww img "$path" --transition-type "$transition" --transition-fps 60 --transition-duration 0.9
        return
    fi
    while IFS= read -r output; do
        awww img "$path" --outputs "$output" --transition-type "$transition" \
            --transition-fps 60 --transition-duration 0.9 &
    done <<< "$outputs"
    wait
}

# ── skwd post-apply hook ─────────────────────────────────────────────────────
if [ "$1" = "apply-qs" ]; then
    path="$2"
    type="$3"   # pass %type% too if you want to skip video/WE
    if [ -f "$path" ] && [ "$type" != "video" ] && [ "$type" != "we" ]; then
        # skwd draws it itself, then runs this hook once per output it changed (also at login and
        # when a monitor reconnects). Redo it with awww's wipe on just those outputs: the ones
        # skwd has saved this image for (monitors.json is written before the hook runs). Wiping
        # *every* output instead let the last screen's pick win everywhere, so a reboot or monitor
        # wake swapped in another screen's older wallpaper.
        targets=$(python3 -I - "$path" <<'PY' 2>/dev/null
import json, os, sys
d = json.load(open(os.path.expanduser("~/.cache/skwd-wall-v2/monitors.json")))
print("\n".join(v["connector"] for v in d.values()
                if (v.get("wallpaper") or {}).get("path") == sys.argv[1]))
PY
)
        # With paper.awww.transitionType set in skwd's config, skwd's own `awww img` is already the
        # wipe: leave outputs that show the image alone. Without it skwd uses awww's default 1 s fade,
        # and the wipe below started on top of that half-done fade (the slow fade after Super+T).
        skwd_wipes=$(python3 -I -c 'import json,os
c = json.load(open(os.path.expanduser("~/.config/skwd-wall-v2/config.json")))
print((c.get("paper", {}).get("awww") or {}).get("transitionType") or "")' 2>/dev/null)
        shown=$(awww query 2>/dev/null)
        if [ -n "$targets" ]; then
            live=$(awww query 2>/dev/null | grep -oP '^: \K[^:]+' | tr -d ' ')
            while IFS= read -r output; do
                grep -qx -- "$output" <<< "$live" || continue
                [ -n "$skwd_wipes" ] && grep -F ": $output: " <<< "$shown" | grep -qF "image: $path" && continue
                awww img "$path" --outputs "$output" --transition-type wipe \
                    --transition-fps 60 --transition-duration 0.9 &
            done <<< "$targets"
            wait
        fi
        wal -q -t -n -i "$path" -o "$HOME/scripts/rofi-contrast.py"
        niri msg action load-config-file >/dev/null 2>&1 || true
    fi
    # overview backdrop (second awww instance): picks up a backdrop changed in skwd, or follows
    # the wallpaper when skwd's backdrop is set to; does nothing when it's already right
    "$HOME/scripts/quickshell/backdrop.sh" >/dev/null 2>&1 &
    exit 0
fi

# ── Super+Shift+T random ─────────────────────────────────────────────────────
if [ "$1" = "random" ]; then
    # dot-files are "hidden" wallpapers (like the dot-folders hidden in skwd's library): never random;
    # nor is the one on screen now, that would look like nothing happened
    now=$(awww query 2>/dev/null | sed -n 's/^.*image: //p' | head -1)
    random_pick=$(find "$WALL_DIR" -maxdepth 1 -type f ! -name '.*' ! -path "${now:-none}" \( \
        -iname "*.jpg" -o -iname "*.jpeg" \
        -o -iname "*.png" -o -iname "*.webp" -o -iname "*.gif" \
    \) | shuf -n 1)

    if [ -f "$random_pick" ]; then
        echo "Wallpaper: $(basename "$random_pick")"
        # Through skwd, so it remembers the pick (it restores its own saved one at login / monitor
        # wake) and runs the apply-qs hook above for the colours and backdrop.
        pgrep -x skwd-walld >/dev/null && skwd-helm apply "$random_pick" >/dev/null 2>&1 && exit 0
        apply_wallpaper "$random_pick" "wipe"
        wal -q -t -n -i "$random_pick" -o "$HOME/scripts/rofi-contrast.py"
        niri msg action load-config-file >/dev/null 2>&1 || true
    fi
    exit 0
fi
