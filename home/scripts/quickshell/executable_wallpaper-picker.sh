#!/usr/bin/env bash
# Open or close the skwd wallpaper picker (Mod+T, the bar's Arch icon: right-click / touch double-tap).
# Already open: close it. Otherwise open it, and once its layer is up:
#  - tell Quickshell (`skwd opened`): on touch-mode screens it puts a copy of the Arch icon over the
#    picker (the picker covers the bar and ignores touch); a tap there closes it
#  - put the on-screen keyboard back on top if it's up (layer surfaces stack in the order they're
#    mapped, so the picker would otherwise cover it)
# and when the picker is gone, `skwd closed` takes the icon away again.
has_layer() { niri msg layers 2>/dev/null | grep -q '"skwd-wall"'; }
if has_layer; then skwd-helm ui hide >/dev/null 2>&1; exit 0; fi

skwd-wall-v2 "$@" >/dev/null 2>&1 &
for _ in $(seq 1 50); do has_layer && break; sleep 0.1; done
has_layer || exit 0
sleep 0.2
on_top() {
    qs ipc call skwd opened >/dev/null 2>&1
    [[ $(qs ipc call osk isShown 2>/dev/null) == true ]] && qs ipc call osk raise >/dev/null 2>&1
}
on_top
# once more a moment later, in case the picker re-maps its layer while it starts up
( sleep 1; has_layer && on_top ) &
while has_layer; do sleep 1; done
qs ipc call skwd closed >/dev/null 2>&1
