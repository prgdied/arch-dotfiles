#!/usr/bin/env bash
# Open or close rofi (bar's Arch icon, Mod+Space, pad/gesture "launcher" bind). Extra args go to rofi.
# Already open: close it. Otherwise open it and, once its layer is up, put the on-screen keyboard back
# on top if it's showing: layer surfaces stack in the order they're mapped, so rofi would cover it, and
# ROFI_OSK=open (Arch icon tapped in touch mode, TouchSheet.qml launcher()): opens the keyboard too.
# rofi's surface fills the screen, so a tap on a covered key lands on rofi and closes it.
pkill -x rofi && exit 0
has_layer() { niri msg layers 2>/dev/null | grep -q '"rofi"'; }

# Portrait screen (a phone streaming upright, 540 px wide at scale 2): six "icon Label" tabs don't fit, so
# show the tabs as icons only (the first word of each display-* in config.rasi).
portrait=()
if niri msg --json focused-output 2>/dev/null | python3 -I -c '
import json, sys
l = (json.load(sys.stdin) or {}).get("logical") or {}
sys.exit(0 if l.get("height", 0) > l.get("width", 0) else 1)'; then
    # a generated config: the normal one + icon-only names. Not -display-X flags or -theme-str: script modes
    # (clipboard, notes, scripts) ignore the flags, and -theme-str garbles the names
    conf=${XDG_CONFIG_HOME:-$HOME/.config}/rofi/config.rasi
    pconf=${XDG_RUNTIME_DIR:-/tmp}/rofi-portrait.rasi
    { echo "@import \"$conf\""
      echo "configuration {"
      sed -nE 's/^\s*(display-[a-z]+):\s*"(\S+)\s.*/    \1: "\2";/p' "$conf"
      echo "}"; } > "$pconf"
    portrait=(-config "$pconf")
fi

# Apps open on the monitor rofi was used on, also when the mouse has moved on or the app is slow:
# this file names the monitor, window-placement.py puts the first new window there. ROFI_LAUNCH marks
# everything started from this rofi. An app that was already running opens the window itself, without that
# mark: for those, the .cmd file lists the programs rofi started (they pass the request on and end).
export ROFI_LAUNCH=$$-$(date +%s%N)
ROFI_LAUNCH_FILE=${XDG_RUNTIME_DIR:-/tmp}/rofi-launch
rm -f "$ROFI_LAUNCH_FILE" "$ROFI_LAUNCH_FILE.cmd"

rofi -show drun "${portrait[@]}" "$@" &
pid=$!
for _ in $(seq 1 30); do has_layer && break; sleep 0.05; done
out=$(niri msg --json layers 2>/dev/null | python3 -I -c '
import json, sys
print(next((l["output"] for l in json.load(sys.stdin) if l["namespace"] == "rofi"), ""))' 2>/dev/null)
[[ -n $out ]] && printf '%s\n%s\n' "$ROFI_LAUNCH" "$out" > "$ROFI_LAUNCH_FILE.new" && mv "$ROFI_LAUNCH_FILE.new" "$ROFI_LAUNCH_FILE"
if [[ $(qs ipc call osk isShown 2>/dev/null) == true ]]; then qs ipc call osk raise >/dev/null 2>&1
elif [[ ${ROFI_OSK:-} == open ]] && kill -0 "$pid" 2>/dev/null; then qs ipc call osk open >/dev/null 2>&1; fi
wait "$pid"; st=$?
[[ -e $ROFI_LAUNCH_FILE ]] || exit "$st"
touch "$ROFI_LAUNCH_FILE"      # the time counts from the moment rofi closed
python3 -I - "$ROFI_LAUNCH" "$ROFI_LAUNCH_FILE.cmd" $$ <<'PY'
import os, sys, time
mark, out, me = b"ROFI_LAUNCH=" + sys.argv[1].encode(), sys.argv[2], {sys.argv[3], str(os.getpid())}
skip = {"sh", "bash", "dash", "zsh", "env", "python3", "setsid", "rofi", "qs", "quickshell", "niri", "sleep"}
names, end = [], time.time() + 1.5
while time.time() < end:                 # Firefox's messenger process lives a few hundred ms
    for pid in filter(str.isdigit, os.listdir("/proc")):
        if pid in me:
            continue
        try:
            with open(f"/proc/{pid}/environ", "rb") as f:
                if mark not in f.read().split(b"\0"):
                    continue
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                arg = f.read().decode(errors="replace").split("\0")
        except OSError:
            continue
        n = os.path.basename(arg[0]).lower()
        if n and n not in skip and n not in names:
            names.append(n)
            with open(out, "w") as f:
                f.write("\n".join([sys.argv[1], *names]) + "\n")
    time.sleep(0.03)
PY
exit "$st"
