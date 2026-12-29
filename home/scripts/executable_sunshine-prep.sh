#!/usr/bin/env bash
# Sunshine stream start/end hook (global_prep_cmd in ~/.config/sunshine/sunshine.conf).
#   sunshine-prep.sh do    stream starting: wake outputs (idle may have DPMS-off'd them ->
#                          "Couldn't find monitor"), hold off dim/lock/screens-off while a client
#                          is connected (controller input doesn't count as activity, so a gaming
#                          session got locked/blanked mid-stream; the hold follows client
#                          connects/disconnects, see watch_clients), and tell touch-mode.sh.
#                          With output_name set in sunshine.conf (a screen used only for streaming,
#                          e.g. an HDMI dummy plug), that screen is also switched to the
#                          resolution/refresh Moonlight asked for.
#   sunshine-prep.sh undo  session quit: stop the watcher, release the hold, that screen back to
#                          the mode it had before the stream.
#   sunshine-prep.sh rotate [portrait|landscape]
#                          turn the stream screen upright or back (rofi "Rotate Desktop"; no argument =
#                          the other way): a portrait custom mode at the last phone's shape + its scale
#                          (OUTPUT_SCALE_PORTRAIT). A stream already running keeps its size: quit the
#                          session in Artemis/Moonlight and reconnect, and "do" sets it from the request.
#   sunshine-prep.sh wake-watch
#                          long-running (started with Sunshine by niri): idle powers off ALL screens,
#                          the stream screen too, and Sunshine looks for that screen BEFORE it runs
#                          "do" -> "Couldn't find monitor [0]" + Fatal, no stream. This follows the log
#                          and wakes the screens when that happens, so a retry connects (often the
#                          same attempt does, since Sunshine tries several encoders in a row).
#                          niri can only DPMS all screens at once: monitors that are plugged in and
#                          merely asleep light up too; monitors switched off at the wall stay dark.
# Sunshine passes the client's request as SUNSHINE_CLIENT_WIDTH/HEIGHT/FPS.

CONF=${XDG_CONFIG_HOME:-$HOME/.config}/sunshine/sunshine.conf
OUT=$(sed -n 's/^[[:space:]]*output_name[[:space:]]*=[[:space:]]*//p' "$CONF" 2>/dev/null | tail -1)
RUN=${XDG_RUNTIME_DIR:-/tmp}
MODEFILE=$RUN/sunshine-output-mode   # the stream screen's mode before the stream
PIDFILE=$RUN/sunshine-idle-inhibit.pid
WATCHFILE=$RUN/sunshine-client-watch.pid
LOG=${SUNSHINE_LOG:-$HOME/.config/sunshine/sunshine.log}
TOUCHCONF=${XDG_CONFIG_HOME:-$HOME/.config}/touch-mode/config   # OUTPUT_SCALE_PORTRAIT
LASTCLIENT=${XDG_CACHE_HOME:-$HOME/.cache}/sunshine/last-client   # WxH the last client asked for (rotate)

hold_on()  { { [[ -f $PIDFILE ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; } && return
             setsid systemd-inhibit --what=idle --who=Sunshine --why="Moonlight stream" sleep infinity \
                 >/dev/null 2>&1 < /dev/null &
             echo $! > "$PIDFILE"; }
hold_off() { [[ -f $PIDFILE ]] && kill "$(cat "$PIDFILE")" 2>/dev/null; rm -f "$PIDFILE"; }
# a client is watching: flag for touch-mode.sh (+ STREAM_AUTOSTART turns touch mode on/off)
streaming() { if [[ $1 == on ]]; then touch "$RUN/sunshine-streaming"; else rm -f "$RUN/sunshine-streaming"; fi
              "$HOME/scripts/touch-mode.sh" auto stream "$1" >/dev/null 2>&1; }

# Sunshine runs "undo" only when the app session is QUIT; a plain disconnect keeps the session for
# resuming, which kept the idle hold (no dim/lock) forever. So while the session exists, follow its
# log: hold idle while at least one client is connected, release it when the last one disconnects.
# Event-driven (tail -F); started by "do", stopped by "undo".
# Rotation is NOT followed here: a resume (reconnect without quitting) doesn't run "do", and the
# size it asks for only shows at min_log_level = debug (huge logs; tried and dropped 12-08). Quit the
# session after turning the phone instead: the next connect runs "do", which sets the new size.
watch_clients() {
    local start n=0
    start=$(grep -a -n "Executing Do Cmd" "$LOG" | tail -n 1 | cut -d: -f1)
    tail -n "+${start:-1}" -F "$LOG" 2>/dev/null | while IFS= read -r line; do
        case $line in
            *"CLIENT CONNECTED"*)    n=$((n + 1)); hold_on; streaming on ;;
            *"CLIENT DISCONNECTED"*) (( n > 0 )) && n=$((n - 1)); (( n == 0 )) && { hold_off; streaming off; } ;;
        esac
    done
}

log() { echo "sunshine-prep: $*" >&2; }

# Switch the stream screen ($OUT) to WxH, refresh <= FPS. Landscape: one of the plug's real modes
# (niri silently falls back to the preferred mode for unknown ones), else a custom mode (a phone's own
# shape, e.g. 2316x1080, so the picture isn't stretched). Portrait (H > W): a custom mode
# of exactly that size: a dummy plug takes any timing, and a real portrait framebuffer is what makes
# the phone show it upright (rotating the output with transform only sends a sideways image).
# Does nothing when the screen already has that size, so a same-orientation reconnect doesn't blink.
set_mode() {
    local kind mode
    read -r kind mode < <(niri msg --json outputs | python3 -I -c '
import json, sys
w, h, fps, out = int(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3] or 60), sys.argv[4]
o = json.load(sys.stdin).get(out) or {}
modes, ci = o.get("modes") or [], o.get("current_mode")
cur = modes[ci] if ci is not None and ci < len(modes) else None
if h > w:
    if cur and (cur["width"], cur["height"]) == (w, h) and abs(cur["refresh_rate"] / 1000 - fps) < 1:
        print("same"); sys.exit()
    print(f"custom {w}x{h}@{fps:g}"); sys.exit()
real = [m for i, m in enumerate(modes) if not (o.get("is_custom_mode") and i == ci)]
ms = [m for m in real if (m["width"], m["height"]) == (w, h)]
ok = [m for m in ms if m["refresh_rate"] / 1000 <= fps + 0.5] or ms
if not ok:   # e.g. a phone held sideways at its own 19.5:9 shape: no such real mode -> custom
    if cur and (cur["width"], cur["height"]) == (w, h) and abs(cur["refresh_rate"] / 1000 - fps) < 1:
        print("same"); sys.exit()
    print(f"custom {w}x{h}@{fps:g}"); sys.exit()
best = max(ok, key=lambda m: m["refresh_rate"])
if cur is best or (cur == best and not o.get("is_custom_mode")): print("same"); sys.exit()
print(f"mode {w}x{h}@{best["refresh_rate"] / 1000:.3f}")
' "$1" "$2" "$3" "$OUT")
    case $kind in
        same)   ;;
        mode)   log "$OUT -> $mode"; niri msg output "$OUT" mode "$mode" ;;
        custom) log "$OUT -> $mode (custom)"; niri msg output "$OUT" custom-mode "$mode" ;;
        *)      log "no ${1}x${2} mode on $OUT, keeping the current one" ;;
    esac
}

# Pen calibration for a WxH stream screen → ~/.config/niri/stream-tablet.kdl (included by niri,
# live-reloaded). The virtual pen (libvirtualhid Pen Tablet) is 16:9 and niri keeps a mapped
# tablet's shape, so on a wider/taller screen one axis is stretched (2316x1080: y x1.21, cursor
# drifts below the pen; 1080x2316: x x3.8). Pre-scaling that axis by the inverse cancels it.
set_pen() {
    [[ -n $OUT ]] || return 0
    local file=${XDG_CONFIG_HOME:-$HOME/.config}/niri/stream-tablet.kdl new
    new=$(python3 -I -c '
import sys
w, h, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
r = (16 / 9) / (w / h)          # pen shape vs screen shape, as niri computes it
sx, sy = (1 / r, 1.0) if r > 1 else (1.0, r)
print(f"""// Written by sunshine-prep.sh for a {w}x{h} stream screen. Do not edit.
input {{
    tablet {{
        map-to-output "{out}"
        calibration-matrix {sx:.4f} 0.0 0.0 0.0 {sy:.4f} 0.0
    }}
}}""")' "$1" "$2" "$OUT") || return 0
    [[ $new == "$(cat "$file" 2>/dev/null)" ]] && return 0
    printf '%s\n' "$new" > "$file"
    log "pen calibration for ${1}x${2}"
}

# Whole-screen scale for that size: OUTPUT_SCALE_PORTRAIT (touch-mode config) when portrait, else 1.
# Bigger text in every app at once; safe mid-stream with capture = wlr (tested 12-08).
set_scale() {
    local want=1 cur
    if (( $2 > $1 )); then
        want=$(sed -n 's/^OUTPUT_SCALE_PORTRAIT=//p' "$TOUCHCONF" 2>/dev/null | tail -1)
        [[ $want =~ ^[0-9]+(\.[0-9]+)?$ ]] || want=1
    fi
    cur=$(niri msg --json outputs | python3 -I -c '
import json, sys
print(((json.load(sys.stdin).get(sys.argv[1]) or {}).get("logical") or {}).get("scale", 1))' "$OUT")
    awk -v a="$cur" -v b="$want" 'BEGIN { exit (a - b > 0.001 || b - a > 0.001) ? 0 : 1 }' || return 0
    log "$OUT scale $cur -> $want"
    niri msg output "$OUT" scale "$want"
}

case $1 in
do)
    niri msg action power-on-monitors
    if [[ -n $OUT && ! -f $MODEFILE ]]; then   # remember the mode to go back to
        niri msg --json outputs | python3 -I -c '
import json, sys
o = json.load(sys.stdin).get(sys.argv[1]) or {}
ms, ci = o.get("modes") or [], o.get("current_mode")
m = ms[ci] if ci is not None and ci < len(ms) else None
if o.get("is_custom_mode"):   # left in a portrait custom mode: go back to the preferred mode
    m = next((x for x in ms if x.get("is_preferred")), None)
if m: print(f"{m["width"]}x{m["height"]}@{m["refresh_rate"] / 1000:.3f}")
' "$OUT" > "$MODEFILE"
    fi
    if [[ -n $OUT && -n $SUNSHINE_CLIENT_WIDTH ]]; then
        mkdir -p "${LASTCLIENT%/*}"; echo "${SUNSHINE_CLIENT_WIDTH}x${SUNSHINE_CLIENT_HEIGHT}" > "$LASTCLIENT"
        set_mode "$SUNSHINE_CLIENT_WIDTH" "$SUNSHINE_CLIENT_HEIGHT" "$SUNSHINE_CLIENT_FPS"
        set_scale "$SUNSHINE_CLIENT_WIDTH" "$SUNSHINE_CLIENT_HEIGHT"
        set_pen "$SUNSHINE_CLIENT_WIDTH" "$SUNSHINE_CLIENT_HEIGHT"
    fi
    hold_on
    if ! { [[ -f $WATCHFILE ]] && kill -0 "$(cat "$WATCHFILE")" 2>/dev/null; }; then
        export -f watch_clients hold_on hold_off streaming; export PIDFILE LOG RUN
        setsid bash -c watch_clients >/dev/null 2>&1 < /dev/null &
        echo $! > "$WATCHFILE"
    fi
    ;;
undo)
    # setsid made the watcher a process-group leader: kill the group (bash + tail)
    [[ -f $WATCHFILE ]] && kill -- -"$(cat "$WATCHFILE")" 2>/dev/null; rm -f "$WATCHFILE"
    hold_off
    streaming off
    if [[ -n $OUT && -s $MODEFILE ]]; then niri msg output "$OUT" mode "$(cat "$MODEFILE")"; fi
    [[ -n $OUT ]] && niri msg output "$OUT" scale 1   # portrait may have scaled it (OUTPUT_SCALE_PORTRAIT)
    rm -f "$MODEFILE" "${XDG_CONFIG_HOME:-$HOME/.config}/niri/stream-tablet.kdl"   # pen back to plain mapping
    ;;
rotate)
    [[ -n $OUT ]] || { log "no output_name in $CONF: nothing to rotate"; exit 1; }
    # current size + refresh; the phone's shape from its last connect (default: a 19.3:9 phone)
    read -r cw ch fps < <(niri msg --json outputs | python3 -I -c '
import json, sys
o = json.load(sys.stdin).get(sys.argv[1]) or {}
ms, ci = o.get("modes") or [], o.get("current_mode")
m = ms[ci] if ci is not None and ci < len(ms) else {"width": 1920, "height": 1080, "refresh_rate": 60000}
print(m["width"], m["height"], round(m["refresh_rate"] / 1000))' "$OUT")
    { IFS=x read -r a b < "$LASTCLIENT"; } 2>/dev/null; [[ $a =~ ^[0-9]+$ && $b =~ ^[0-9]+$ ]] || { a=1080; b=2316; }
    short=$(( a < b ? a : b )); long=$(( a < b ? b : a ))
    want=${2:-$( (( ch > cw )) && echo landscape || echo portrait )}
    case $want in
        portrait)  w=$short h=$long ;;
        landscape) w=$long h=$short ;;
        *) echo "usage: $0 rotate [portrait|landscape]" >&2; exit 2 ;;
    esac
    set_mode "$w" "$h" "$fps"; set_scale "$w" "$h"; set_pen "$w" "$h"
    command -v notify-send >/dev/null && notify-send -a Sunshine "Desktop turned $want" \
        "$OUT is now ${w}x${h}. Streaming? Quit the session and reconnect so the phone gets the new shape."
    ;;
wake-watch)
    exec 9> "$RUN/sunshine-wake-watch.lock"
    flock -n 9 || { log "wake-watch already running"; exit 0; }
    last=0
    tail -n 0 -F "$LOG" 2>/dev/null | while IFS= read -r line; do
        [[ $line == *"Couldn't find monitor"* ]] || continue
        now=$(date +%s); (( now - last < 10 )) && continue   # one probe logs this a dozen times
        last=$now
        log "Sunshine can't see ${OUT:-its screen} (powered off by idle?): power-on-monitors"
        niri msg action power-on-monitors
    done
    ;;
*) echo "usage: $0 do|undo|rotate [portrait|landscape]|wake-watch" >&2; exit 2 ;;
esac
exit 0
