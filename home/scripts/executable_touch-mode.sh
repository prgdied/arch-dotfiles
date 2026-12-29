#!/usr/bin/env bash
# Touch mode: use the desktop by touch. Works with any touchscreen: a laptop's, a Steam Deck's,
# a tablet's, or Sunshine's virtual one (Moonlight native touch).
#   touch-mode.sh [toggle]|on|off|status    turn it on/off with your saved settings
#   touch-mode.sh options | --options        settings menu (also: ☰ → Gestures & controls → Options)
#   touch-mode.sh binds                      gesture + controller bind editor (binds.py menu)
#   touch-mode.sh refresh                    re-apply settings while on (no scale change)
#   touch-mode.sh set KEY VALUE / get KEY    change one setting from scripts
#   touch-mode.sh barsize 1|1.5|2 / autostart on|off   (shortcuts for "set")
#
# On:  bigger bar on that screen, a ☰ handle + action sheet (quickshell TouchSheet.qml) and swipe
#      gestures (lisgd) on the touchscreen. Off: all gone again. Never changes the output scale
#      (that crashed Sunshine's encoder mid-stream) or the niri config.
#
# Gestures: set in scripts/input/binds.py (defaults) + ~/.config/touch-mode/binds (your changes;
#   touch-mode.sh binds = the editor, also ☰ → Gestures & controls → Edit binds). Defaults:
#   2 fingers ← / → next / previous column, ↑ / ↓ workspace below / above (content follows the
#   fingers), 3 fingers ← / → column narrower / wider, ↑ fullscreen, ↓ float / tile, 1 finger in
#   from the left / right edge previous / next column, up from the bottom edge overview, down from
#   the top edge the action sheet; 4-finger swipes free.
#   3-finger tap (TAP_FINGERS): on-screen keyboard (scripts/input/touchtap.py)
#
# Settings: ~/.config/touch-mode/config (KEY=value lines), all optional:
#   SCREENS=auto       which screens get touch mode: auto (the touchscreen's own screen, see output()),
#                      all, or a comma-separated list of output names (DP-1,HDMI-A-1)
#   HANDLE=auto        the ☰ handle: auto (only where something is touched: shown with a real touchscreen;
#                      with Sunshine's virtual one or none, hidden until the first touch, so a TV / controller
#                      stream gets no ☰ and a phone stream gets it on its first touch), on (always),
#                      off (never; gestures / controller still work)
#   BAR_SCALE=1.5      bar size on the touch screen: 1, 1.5 or 2
#   BAR_WIDGETS=auto   hardware stats + weather on that bar: auto (only if they fit), hide, show
#   GESTURES=on        off = ☰ and the sheet only (e.g. Moonlight trackpad mode: no touch events)
#   EDGE=medium        edge-swipe zone: narrow (15% of the screen height), medium (22%), wide (28%)
#   AUTOSTART=off      on = turn touch mode on at every login (niri runs "touch-mode.sh startup")
#   AUTOROTATE=on      turn the built-in screen the way the device is held, while touch mode is on. Needs an
#                      accelerometer (tablets, 2-in-1s) + iio-sensor-proxy; without one nothing happens.
#                      Other screens never turn. Off (or touch mode off): back to the normal position
#   TAP_FINGERS=3      fingers for the keyboard tap: 3, or 4 (stock Moonlight shows the phone keyboard on 3)
#   OSK_SIZE=small     on-screen keyboard size: small, large, full (screen width); also its size key
#   OSK_RESERVE=off    on-screen keyboard floats over windows (◐ = see-through); on = it pushes them up
#   PAD_SHEET=select   controller button to hold for the action sheet: select, guide, start, off
#   PAD_MOUSE=start    controller button to hold for mouse mode: start, guide, select, off
#   PAD_HYBRID=on      mouse mode + the sheet / keyboard: the menu gets the D-pad + face buttons, the
#                      pointer keeps the sticks + triggers; off = the menu gets the whole controller
#   PAD_AUTOSTART=off  on = touch mode on while a controller is connected (off when it disconnects)
#   STREAM_AUTOSTART=off  on = touch mode on while a Sunshine/Moonlight client is connected
#   Portrait (a screen taller than wide, e.g. a phone streaming upright; options -> v), read by Quickshell
#   directly, so they apply with touch mode on or off:
#   OSK_RESERVE_PORTRAIT=same  keyboard pushes windows up there: same (as OSK_RESERVE), on, off
#   BAR_SCALE_PORTRAIT=2.2     bar size there: 1.5, 2, 2.2, 2.5 or 3 (in screen pixels: not multiplied by
#                              the output scale below)
#   OUTPUT_SCALE_PORTRAIT=1    whole-screen scale (text, apps, everything) of the Sunshine dummy plug while
#                              a phone streams upright: 1, 1.25, 1.5, 1.75, 2 (sunshine-prep.sh applies it)
#   (auto-started touch mode is only turned off again by the thing that started it)
# Env: TOUCH_DEVICE=/dev/input/eventN, TOUCH_OUTPUT=NAME, ROTATE_OUTPUT=NAME override the auto-detection.
# Moonlight note: its mouse modes (touch = pointer, trackpad) send no touch events, so gestures
# only work with native touch (Artemis "Multi-touch"); ☰ and the sheet work either way.

CONF_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/touch-mode
CONF=$CONF_DIR/config
STATE=${XDG_RUNTIME_DIR:-/tmp}/touch-mode
LISGD=$(command -v lisgd || echo "$HOME/.local/bin/lisgd")

# ---------------------------------------------------------------- settings
declare -A DEF=([SCREENS]=auto [HANDLE]=auto [BAR_SCALE]=1.5 [BAR_WIDGETS]=auto [GESTURES]=on [EDGE]=medium [AUTOSTART]=off [AUTOROTATE]=on [OSK_RESERVE]=off [OSK_SIZE]=small [TAP_FINGERS]=3
                [PAD_SHEET]=select [PAD_MOUSE]=start [PAD_AUTOSTART]=off [STREAM_AUTOSTART]=off [PAD_HYBRID]=on
                [OSK_RESERVE_PORTRAIT]=same [BAR_SCALE_PORTRAIT]=2.2 [OUTPUT_SCALE_PORTRAIT]=1)
declare -A OK=([HANDLE]="auto on off" [BAR_SCALE]="1 1.5 2" [BAR_WIDGETS]="auto hide show" [GESTURES]="on off"
               [EDGE]="narrow medium wide" [AUTOSTART]="on off" [AUTOROTATE]="on off" [OSK_RESERVE]="off on" [OSK_SIZE]="small large full" [TAP_FINGERS]="3 4"
               [PAD_SHEET]="select guide start off" [PAD_MOUSE]="start guide select off"
               [PAD_AUTOSTART]="off on" [STREAM_AUTOSTART]="off on" [PAD_HYBRID]="on off"
               [OSK_RESERVE_PORTRAIT]="same on off" [BAR_SCALE_PORTRAIT]="1.5 2 2.2 2.5 3"
               [OUTPUT_SCALE_PORTRAIT]="1 1.25 1.5 1.75 2")
get() {
    local v; v=$(sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tail -1)
    if [[ -z $v ]]; then   # settings from before the config file
        [[ $1 == BAR_SCALE ]] && v=$(cat "$CONF_DIR/bar-scale" 2>/dev/null)
        [[ $1 == AUTOSTART && -f $CONF_DIR/autostart ]] && v=on
    fi
    echo "${v:-${DEF[$1]}}"
}
set_conf() {   # KEY VALUE
    if [[ $1 == SCREENS ]]; then
        [[ $2 =~ ^(auto|all|[A-Za-z0-9_.-]+(,[A-Za-z0-9_.-]+)*)$ ]] \
            || { echo "SCREENS: auto, all or output names like DP-1,HDMI-A-1" >&2; return 2; }
    else
        [[ -n ${OK[$1]} ]] || { echo "unknown setting $1 (${!OK[*]} SCREENS)" >&2; return 2; }
        [[ " ${OK[$1]} " == *" $2 "* ]] || { echo "$1: one of ${OK[$1]}" >&2; return 2; }
    fi
    mkdir -p "$CONF_DIR"
    [[ -f $CONF ]] || printf '# touch-mode.sh settings (touch-mode.sh options)\n' > "$CONF"
    if grep -q "^$1=" "$CONF"; then sed -i "s/^$1=.*/$1=$2/" "$CONF"; else echo "$1=$2" >> "$CONF"; fi
    rm -f "$CONF_DIR/bar-scale" "$CONF_DIR/autostart"   # old single-setting files
}

# edge zone as a share of the screen height (was a fixed 100/200/300 px: 200 px is 28 % of a 720p
# stream, so ordinary scrolls that started in the top/bottom quarter opened the sheet / overview)
# 9 % was too tight on a phone (Android takes the outermost strip, letterboxing hides the sides)
# medium from logged swipes (12-03): edge swipes started 8-29 % in, scrolls around 55-65 %
edge_scale() { case $(get EDGE) in narrow) echo 15 ;; wide) echo 28 ;; *) echo 22 ;; esac; }   # % of height

# ---------------------------------------------------------------- detection
device_name() {   # name of an /dev/input/eventN
    awk -v ev="${1##*/}" '/^N: Name=/ {n=$0} /^H: Handlers=/ && $0 ~ ev"( |$)" {sub(/^N: Name="/,"",n); sub(/"$/,"",n); print n; exit}' \
        /proc/bus/input/devices
}
touch_device() {   # newest touchscreen: an on-screen (INPUT_PROP_DIRECT) device that tracks fingers
    # (ABS_MT_POSITION_X/Y), whatever it's called: "libvirtualhid Touchscreen" (Sunshine),
    # "Wacom HID ... Finger" (laptops), etc. Skips touchpads, pens and absolute mice.
    # The newest one (highest input number) wins: Sunshine can leave an earlier stream's touchscreen
    # behind, and taking the first one listed meant watching that dead one (no 3-finger tap, no swipes).
    [[ -n $TOUCH_DEVICE ]] && { echo "$TOUCH_DEVICE"; return; }
    python3 -c '
import re
found = ""
for b in open("/proc/bus/input/devices").read().split("\n\n"):
    ev = re.search(r"event\d+", b); p = re.search(r"B: PROP=(\S+)", b); a = re.search(r"B: ABS=([0-9a-f ]+)", b)
    if not (ev and p and a): continue
    bits = int("".join(w.zfill(16) for w in a.group(1).split()), 16)
    if int(p.group(1), 16) & 2 and bits >> 0x35 & 1 and bits >> 0x36 & 1:
        found = "/dev/input/" + ev.group(0)
if found: print(found)'
}
all_outputs() {   # enabled outputs, left to right
    niri msg --json outputs | python3 -c "
import json,sys; o=json.load(sys.stdin)
print('\n'.join(n for _,n in sorted(((v.get('logical') or {}).get('x',0), n) for n,v in o.items() if v.get('current_mode') is not None)))"
}
outputs() {   # touch mode's screens, comma-separated (SCREENS); auto = output()
    local want; want=$(get SCREENS)
    [[ -n $TOUCH_OUTPUT || $want == auto ]] && { output; return; }
    local all; all=$(all_outputs)
    if [[ $want == all ]]; then paste -sd, <<<"$all"; return; fi
    local n l=()
    for n in ${want//,/ }; do grep -qx -- "$n" <<<"$all" && l+=("$n"); done
    if (( ${#l[@]} )); then (IFS=,; echo "${l[*]}"); else output; fi   # none connected: auto
}
handles() {   # screens that get a ☰ (comma-separated, "-" = none) for touch mode's screens $1
    case $(get HANDLE) in
        on)  echo "$1" ;;
        off) echo - ;;
        *)   # only where there's something being touched. Sunshine's virtual touchscreen can't tell a
             # phone from a TV (and old ones linger), so it counts once touched (touchtap.py -> touched)
             local dev; dev=$(touch_device)
             if [[ -z $dev || $(device_name "$dev") == libvirtualhid* ]] && [[ ! -f $STATE/touched && $(get GESTURES) == on ]]; then   # (gestures off: no watcher, so shown)
                 echo -
             elif [[ ${AUTO_SRC:-$(cat "$STATE/auto" 2>/dev/null)} == pad ]]; then
                 primary "$1"   # controller turned it on: just the touched screen
             else echo "$1"; fi ;;
    esac
}
primary() {   # the screen gestures are measured on: the touchscreen's own if it's in the list, else the first
    local g; g=$(output)
    [[ ,$1, == *,$g,* ]] && echo "$g" || echo "${1%%,*}"
}
output() {   # the screen the touchscreen belongs to
    [[ -n $TOUCH_OUTPUT ]] && { echo "$TOUCH_OUTPUT"; return; }
    local dev; dev=$(touch_device)
    if [[ -z $dev || $(device_name "$dev") == libvirtualhid* ]]; then
        local o; o=$(sed -n 's/^output_name *= *//p' ~/.config/sunshine/sunshine.conf 2>/dev/null)
        [[ -n $o ]] && { echo "$o"; return; }
    fi
    niri msg --json outputs | python3 -c "
import json,sys; o=json.load(sys.stdin)
print(next((n for n in o if n.startswith(('eDP','LVDS','DSI'))), ''))" | grep . \
        || niri msg --json focused-output | python3 -c "import json,sys; print(json.load(sys.stdin)['name'])"
}
note() { notify-send -a "Touch mode" -i input-touchscreen "$1" "$2"; }
is_on() { [[ -f $STATE/on ]]; }

# ---------------------------------------------------------------- gestures
gestures() {   # run lisgd on the touch device; wait for one to appear, restart if it goes away
    local out=$1 s=$2 tf=${3:-3} w h turn
    read -r w h < <(niri msg --json outputs | python3 -c "
import json,sys; o=json.load(sys.stdin).get('$out') or {}
m=(o.get('modes') or [{}])[o.get('current_mode') or 0]; print(m.get('width',1920), m.get('height',1080))")
    s=$(awk -v h="$h" -v p="$s" 'BEGIN { printf "%.2f", h * p / 100 / 50 }')   # lisgd -s = x 50 px
    # autorotate.py writes here after turning the screen: restart lisgd at once
    local idle; [[ -p $STATE/wake ]] || mkfifo "$STATE/wake"; exec {idle}<>"$STATE/wake"
    while true; do
        local dev devs now; dev=$(touch_device)
        # lisgd reads the raw touchscreen: tell it how the screen is turned (its -o counts the other way round)
        turn=$(niri msg --json outputs | python3 -c "
import json,re,sys; o=json.load(sys.stdin).get('$out') or {}
m=re.search(r'\d+', (o.get('logical') or {}).get('transform') or ''); print((4 - int(m[0]) // 90) % 4 if m else 0)")
        # the device list as it was when $dev was picked: a device that comes and goes while lisgd
        # starts (a test device, a short Sunshine stream) still counts as a change below
        devs=(/dev/input/event* /sys/class/input/input*); devs="${devs[*]}"
        if [[ -n $dev ]]; then
            # 3-finger tap = keyboard (lisgd only does swipes)
            python3 "$HOME/scripts/input/touchtap.py" "$dev" "$tf" >>"$STATE/lisgd.log" 2>&1 & local tap=$!
            # -s: edge zones s x 50 px (EDGE % of the height; lisgd's default 50 px sits under
            # Android's own edge gestures on a phone),
            # forgiving: -t 60 short swipes count, -r 35 up to 35 degrees off straight, -m 1500 slow
            # swipes count (1-finger ones are kept from misfiring by the edge zone instead); -v: log
            # gestures from binds.py (defaults + ~/.config/touch-mode/binds); a "none" isn't passed at all
            local -a g=(); local spec
            while IFS= read -r spec; do g+=(-g "$spec"); done < <(python3 "$HOME/scripts/input/binds.py" lisgd)
            "$LISGD" -d "$dev" -o "${turn:-0}" -w "$w" -h "$h" -s "$s" -t 60 -r 35 -m 1500 -v "${g[@]}" \
                >>"$STATE/lisgd.log" 2>&1 & local lp=$!
            # a new touchscreen (next stream) while this one is still there: move over to it. Checked
            # only when the set of input devices changes (a glob, no process per check)
            local woken=
            while kill -0 "$lp" 2>/dev/null; do
                read -rt 3 -u "$idle" _ && { woken=1; kill "$lp" 2>/dev/null; break; }
                # /sys/class/input/inputN numbers are never reused: a touchscreen rebuilt under the same
                # eventN (iptsd after suspend) still shows up as a change, so lisgd moves to the new one
                now=(/dev/input/event* /sys/class/input/input*); now="${now[*]}"
                # restart on any change (cheap, rare), or if the device is gone (lisgd keeps running on it)
                [[ $now != "$devs" || ! -e $dev ]] && kill "$lp" 2>/dev/null
            done
            wait "$lp" 2>/dev/null
            kill "$tap" 2>/dev/null
            [[ -n $woken ]] && continue
        fi
        sleep 2
    done
}
start_gestures() {
    [[ $(get GESTURES) == on && -x $LISGD ]] || return 0
    setsid bash -c "$(declare -f gestures touch_device); LISGD='$LISGD' STATE='$STATE' TOUCH_DEVICE='$TOUCH_DEVICE' gestures '$1' '$(edge_scale)' '$(get TAP_FINGERS)'" \
        >/dev/null 2>&1 < /dev/null &
    echo $! > "$STATE/pid"
}
stop_gestures() {
    [[ -f $STATE/pid ]] && kill -- -"$(cat "$STATE/pid")" 2>/dev/null
    rm -f "$STATE/pid"
    pkill -u "$USER" -f "^$LISGD -d" 2>/dev/null
}

# ---------------------------------------------------------------- rotation
panel() {   # the built-in screen, if it is one of touch mode's screens $1: the sensor turns with that one
    [[ -n $ROTATE_OUTPUT ]] && { echo "$ROTATE_OUTPUT"; return; }
    tr , '\n' <<<"$1" | grep -m1 -E '^(eDP|LVDS|DSI)'
}
start_rotate() {   # already running: leave it
    local p; [[ $(get AUTOROTATE) == on ]] && command -v monitor-sensor >/dev/null && p=$(panel "$1") || return 0
    [[ -f $STATE/rotate-pid ]] && kill -0 -- -"$(cat "$STATE/rotate-pid")" 2>/dev/null && return 0
    setsid python3 "$HOME/scripts/input/autorotate.py" "$p" "$STATE" >>"$STATE/rotate.log" 2>&1 < /dev/null &
    echo $! > "$STATE/rotate-pid"
}
stop_rotate() {   # and back to how the screen was before
    [[ -f $STATE/rotate-pid ]] && kill -- -"$(cat "$STATE/rotate-pid")" 2>/dev/null
    local o t; read -r o t 2>/dev/null < "$STATE/rotate-base" && niri msg output "$o" transform "$t" >/dev/null 2>&1
    rm -f "$STATE/rotate-pid" "$STATE/rotate-base"
}

# ---------------------------------------------------------------- on / off
apply_shell() {   # bar size + widgets + sheet on the touch output
    local out=$1 hd; hd=$(handles "$out")
    echo "$out $(get BAR_SCALE) $(get BAR_WIDGETS) $hd" > "$STATE/on"
    qs ipc call touch setHandles "$hd" >/dev/null 2>&1
    qs ipc call touch setBarScale "$(get BAR_SCALE)" >/dev/null 2>&1
    qs ipc call touch setBarWidgets "$(get BAR_WIDGETS)" >/dev/null 2>&1
    qs ipc call touch setActive true "$out" >/dev/null 2>&1
}
touched() {   # touchtap.py: first touch of this touch-mode session -> show the ☰ (HANDLE=auto)
    is_on && [[ ! -f $STATE/touched ]] || return 0
    : > "$STATE/touched"
    [[ $(get HANDLE) == auto ]] || return 0
    local out bs bw hd; read -r out bs bw _ < "$STATE/on"; hd=$(handles "$out")
    echo "$out $bs $bw $hd" > "$STATE/on"
    qs ipc call touch setHandles "$hd" >/dev/null 2>&1
}
on() {
    is_on && { note "Touch mode" "Already on"; return; }
    mkdir -p "$STATE"
    local out; out=$(outputs)
    apply_shell "$out"
    start_gestures "$(primary "$out")"
    start_rotate "$out"
    local dev g=""; dev=$(touch_device)
    if [[ $(get GESTURES) == off ]]; then g="Gestures off."
    elif [[ ! -x $LISGD ]]; then g="Gestures need lisgd (yay -S lisgd)."
    elif [[ -n $dev ]]; then g="Gestures on $(device_name "$dev")."
    else g="Gestures start when a touchscreen appears."; fi
    note "Touch mode on (${out//,/, })" "$g Tap ☰ (top right) for the action sheet. Settings: ☰ → Gestures → Options, or touch-mode.sh options"
}
off() {
    is_on || { note "Touch mode" "Already off"; return; }
    stop_gestures; stop_rotate
    qs ipc call touch setActive false "" >/dev/null 2>&1
    rm -rf "$STATE"
    note "Touch mode off" ""
}
refresh() {   # re-apply settings while on; never touches the output scale
    is_on || return 0
    local out; read -r out _ < "$STATE/on"
    [[ ${1:-} == screens ]] && out=$(outputs)   # SCREENS changed
    [[ $(get AUTOROTATE) == on && -n $(panel "$out") ]] || stop_rotate
    stop_gestures; start_gestures "$(primary "$out")"
    start_rotate "$out"
    apply_shell "$out"
}

# ---------------------------------------------------------------- automatic on/off
# touch-mode.sh auto pad|stream on|off: from Controller.qml (controller connected / last one gone)
# and sunshine-prep.sh (client connected / last one left). Only acts if that trigger is enabled,
# and only turns off what it turned on itself.
auto() {
    local src=$1 want=$2 key
    case $src in pad) key=PAD_AUTOSTART ;; stream) key=STREAM_AUTOSTART ;; *) return 2 ;; esac
    if [[ $want == on ]]; then
        [[ $(get "$key") == on ]] || return 0
        if is_on; then refresh; return 0; fi   # e.g. a stream starts: its touchscreen may get a ☰ now
        AUTO_SRC=$src
        local dev; dev=$(touch_device)
        if [[ $src == pad && $(get SCREENS) == auto && ! -f ${XDG_RUNTIME_DIR:-/tmp}/sunshine-streaming \
              && ( -z $dev || $(device_name "$dev") == libvirtualhid* ) ]]; then
            # a controller at the desk (no stream, no real touchscreen): the screen in front of you
            TOUCH_OUTPUT=$(niri msg --json focused-output | python3 -c "import json,sys; print(json.load(sys.stdin)['name'])")
        fi
        on && echo "$src" > "$STATE/auto"
    else
        is_on && [[ $(cat "$STATE/auto" 2>/dev/null) == "$src" ]] && off
        return 0
    fi
}

# ---------------------------------------------------------------- options menu (terminal)
options() {
    if [[ ! -t 0 ]]; then   # from the sheet / rofi: open in a terminal
        exec foot -a foot-touchmode -T "Touch mode options" -- "$0" options
    fi
    local -a keys=(BAR_SCALE BAR_WIDGETS GESTURES EDGE AUTOSTART TAP_FINGERS OSK_RESERVE OSK_SIZE PAD_SHEET PAD_MOUSE PAD_AUTOSTART STREAM_AUTOSTART PAD_HYBRID)
    local -a hot=(1 2 3 4 5 6 7 8 9 0 - = m)
    local -A label=([BAR_SCALE]="Bar size on the touch screen" [BAR_WIDGETS]="Hardware stats + weather on that bar"
                    [GESTURES]="Swipe gestures" [EDGE]="Edge-swipe zone" [AUTOSTART]="Turn on at login"
                    [TAP_FINGERS]="Fingers to tap for the keyboard" [OSK_RESERVE]="Keyboard: push windows up (off = float)" [OSK_SIZE]="Keyboard size" [PAD_SHEET]="Hold for the action sheet"
                    [PAD_MOUSE]="Hold for mouse mode" [PAD_AUTOSTART]="Turn on when a controller connects"
                    [STREAM_AUTOSTART]="Turn on when a stream starts" [PAD_HYBRID]="Mouse + menu split")
    local -A help=([BAR_SCALE]="1 = normal, 1.5 / 2 = bigger touch targets"
                   [BAR_WIDGETS]="auto = only if they fit, hide = less clutter, show = always"
                   [GESTURES]="off for Moonlight trackpad mode (no touch events there)"
                   [EDGE]="wider = easier edge swipes, narrower = fewer accidental ones"
                   [AUTOSTART]="for tablets, Steam Deck, touchscreen laptops"
                   [TAP_FINGERS]="4 if a 3-finger tap opens your phone's own keyboard (Moonlight)"
                   [OSK_RESERVE]="off = floats over windows (use ◐ to see through it)"
                   [OSK_SIZE]="full = edge to edge (phones); also the keyboard's size key"
                   [PAD_SHEET]="controller button; guide if a game needs a long Select"
                   [PAD_MOUSE]="left stick pointer, A click, B right click, Y keyboard"
                   [PAD_AUTOSTART]="off again when the last controller disconnects"
                   [STREAM_AUTOSTART]="Sunshine/Artemis/Moonlight client connects; off when it leaves"
                   [PAD_HYBRID]="mouse mode + a menu: sticks stay the mouse; off = the menu gets the whole pad")
    while true; do
        clear
        printf '\e[1m Touch mode options\e[0m   (%s)\n\n' "$(is_on && echo "on now" || echo "off now")"
        local i k
        for i in "${!keys[@]}"; do
            k=${keys[$i]}
            (( i == 0 )) && printf '  \e[1;34mTouch\e[0m\n  \e[1;36ms\e[0m  %-42s \e[1m%s\e[0m\n     \e[2m%s\e[0m\n' \
                "Screens" "$(get SCREENS)" "auto = the touchscreen's screen, all, or pick displays"
            printf '  \e[1;36mh\e[0m  %-42s \e[1m%s\e[0m\n     \e[2m%s\e[0m\n' \
                "☰ handle in the corner" "$(get HANDLE)" "auto = hidden where only a controller can reach it"
            (( i == 0 )) && printf '  \e[1;36mr\e[0m  %-42s \e[1m%s\e[0m\n     \e[2m%s\e[0m\n' \
                "Turn the screen with the device" "$(get AUTOROTATE)" "needs a rotation sensor (tablets, 2-in-1s); built-in screen only"
            (( i == 8 )) && printf '\n  \e[1;34mController\e[0m\n'
            printf '  \e[1;36m%s\e[0m  %-42s \e[1m%s\e[0m\n     \e[2m%s\e[0m\n' "${hot[$i]}" "${label[$k]}" "$(get "$k")" "${help[$k]}"
        done
        printf '\n  \e[1;36mv\e[0m  vertical (portrait) settings\n'
        printf '  \e[1;36mk\e[0m  gesture + controller binds\n'
        printf '  \e[1;36mt\e[0m  turn touch mode %s now\n  \e[1;36mq\e[0m  done\n\n  Press a number to change a setting: ' "$(is_on && echo off || echo on)"
        local c; read -rsn1 c; echo
        case $c in
            [0-9=-]|m|M) k=; for i in "${!hot[@]}"; do [[ ${hot[$i]} == "${c,,}" ]] && k=${keys[$i]}; done
                   local -a vals=(${OK[$k]}); local cur j next=${vals[0]}; cur=$(get "$k")
                   for j in "${!vals[@]}"; do [[ ${vals[$j]} == "$cur" ]] && next=${vals[$(( (j+1) % ${#vals[@]} ))]}; done
                   set_conf "$k" "$next"; refresh ;;
            s|S) screens_menu ;;
            v|V) portrait_menu ;;
            k|K) binds_menu ;;
            h|H) local hv=$(get HANDLE); case $hv in auto) hv=on ;; on) hv=off ;; *) hv=auto ;; esac
                 set_conf HANDLE "$hv"; refresh ;;
            r|R) [[ $(get AUTOROTATE) == on ]] && set_conf AUTOROTATE off || set_conf AUTOROTATE on; refresh ;;
            t|T) is_on && off || on ;;
            q|Q|"") break ;;
        esac
    done
}

portrait_menu() {   # settings that differ on a portrait screen (Quickshell reads them from the config)
    local -a keys=(OUTPUT_SCALE_PORTRAIT OSK_RESERVE_PORTRAIT BAR_SCALE_PORTRAIT)
    local -A label=([OSK_RESERVE_PORTRAIT]="Keyboard: push windows up" [BAR_SCALE_PORTRAIT]="Bar size"
                    [OUTPUT_SCALE_PORTRAIT]="Text + app size (screen scale)")
    local -A help=([OSK_RESERVE_PORTRAIT]="same = like the normal setting (now: $(get OSK_RESERVE)); on = windows move up"
                   [BAR_SCALE_PORTRAIT]="bigger = easier with thumbs; the normal touch bar is $(get BAR_SCALE)"
                   [OUTPUT_SCALE_PORTRAIT]="the streamed screen only; applies at the next rotation / reconnect")
    while true; do
        clear
        printf '\e[1m Vertical (portrait) settings\e[0m\n  \e[2mused on a screen taller than it is wide, e.g. a phone streaming upright\e[0m\n\n'
        local i k
        for i in "${!keys[@]}"; do
            k=${keys[$i]}
            printf '  \e[1;36m%s\e[0m  %-42s \e[1m%s\e[0m\n     \e[2m%s\e[0m\n' "$((i + 1))" "${label[$k]}" "$(get "$k")" "${help[$k]}"
        done
        printf '\n  \e[1;36mq\e[0m  back\n\n  Press a number to change a setting: '
        local c; read -rsn1 c; echo
        case $c in
            [1-9]) (( c <= ${#keys[@]} )) || continue
                   k=${keys[$((c - 1))]}
                   local -a vals=(${OK[$k]}); local cur j next=${vals[0]}; cur=$(get "$k")
                   for j in "${!vals[@]}"; do [[ ${vals[$j]} == "$cur" ]] && next=${vals[$(( (j+1) % ${#vals[@]} ))]}; done
                   set_conf "$k" "$next" ;;
            q|Q|"") break ;;
        esac
    done
}

binds_menu() {   # gestures + controller mouse-mode buttons (binds.py)
    if [[ ! -t 0 ]]; then
        exec foot -a foot-touchmode -T "Gestures & controller binds" -- "$0" binds
    fi
    python3 "$HOME/scripts/input/binds.py" menu
}

screens_menu() {   # SCREENS: auto / all / individual displays
    while true; do
        clear
        local cur; cur=$(get SCREENS)
        local -a outs; mapfile -t outs < <(all_outputs)
        printf '\e[1m Touch mode screens\e[0m   (now: %s)\n\n' "$cur"
        printf '  \e[1;36ma\e[0m  Automatic%s\n     \e[2m%s\e[0m\n' "$([[ $cur == auto ]] && echo '  ✓')" \
            "the touchscreen's screen: Sunshine's output while streaming, a laptop's built-in one, else focused"
        printf '  \e[1;36ml\e[0m  All screens%s\n\n' "$([[ $cur == all ]] && echo '  ✓')"
        local i on
        for i in "${!outs[@]}"; do
            on=" "; [[ $cur == all || ,$cur, == *,${outs[$i]},* ]] && on="x"
            printf '  \e[1;36m%s\e[0m  [%s] %s\n' "$((i + 1))" "$on" "${outs[$i]}"
        done
        printf '\n  \e[1;36mq\e[0m  back\n\n  Press a number to toggle a display: '
        local c; read -rsn1 c; echo
        case $c in
            a|A) set_conf SCREENS auto ;;
            l|L) set_conf SCREENS all ;;
            [1-9]) (( c <= ${#outs[@]} )) || continue
                   local n=${outs[$((c - 1))]} l=() o
                   for o in "${outs[@]}"; do   # start from what's ticked now
                       [[ $cur == all || ,$cur, == *,$o,* ]] && l+=("$o")
                   done
                   [[ $cur == auto ]] && l=()
                   if [[ " ${l[*]} " == *" $n "* ]]; then l=("${l[@]/$n}"); else l+=("$n"); fi
                   local k=(); for o in "${outs[@]}"; do [[ " ${l[*]} " == *" $o "* ]] && k+=("$o"); done
                   if (( ${#k[@]} == 0 )); then set_conf SCREENS auto
                   elif (( ${#k[@]} == ${#outs[@]} )); then set_conf SCREENS all
                   else set_conf SCREENS "$(IFS=,; echo "${k[*]}")"; fi ;;
            q|Q|"") break ;;
            *) continue ;;
        esac
        refresh screens
    done
}

# ---------------------------------------------------------------- main
case ${1:-toggle} in
    toggle) is_on && off || on ;;
    on) on ;; off) off ;;
    status) is_on && echo on || echo off ;;
    refresh) refresh ;;
    options|-o|--options|-options) options ;;
    binds|--binds) binds_menu ;;
    set) set_conf "$2" "$3" && { [[ $2 == SCREENS ]] && refresh screens || refresh; } ;;
    screens) screens_menu ;;
    get) get "$2" ;;
    barsize) [[ $2 == status || -z $2 ]] && get BAR_SCALE || { set_conf BAR_SCALE "$2" && refresh; } ;;
    autostart) [[ $2 == status || -z $2 ]] && get AUTOSTART || set_conf AUTOSTART "$2" ;;
    auto) auto "$2" "$3" ;;
    touched) touched ;;
    startup) [[ $(get AUTOSTART) == on ]] && { sleep 3; on; }; exit 0 ;;   # niri at login; waits for quickshell
    *) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
