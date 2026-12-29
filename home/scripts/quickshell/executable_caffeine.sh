#!/usr/bin/env bash
# Caffeine (power menu toggle): blocks idle (Idle.qml: dim / lock / screens off) until turned off.
#   caffeine.sh on | off | restore | status
# The choice is remembered in ~/.local/state/caffeine, and quickshell runs "restore" when it starts,
# so it survives quickshell restarts and reboots. The inhibitor runs detached from quickshell (setsid)
# and under flock, so several screens' power menus restoring at once still start only one.
state=${XDG_STATE_HOME:-$HOME/.local/state}/caffeine
lock=${XDG_RUNTIME_DIR:-/tmp}/caffeine.lock
running() { pgrep -f 'systemd-inhibit.*Caffeine' >/dev/null; }
start() {
    running || setsid -f flock -n "$lock" \
        systemd-inhibit --what=idle --who=PowerMenu --why=Caffeine --mode=block sleep infinity >/dev/null 2>&1
}
case $1 in
    on)      mkdir -p "${state%/*}"; touch "$state"; start ;;
    off)     rm -f "$state"; pkill -f 'systemd-inhibit.*Caffeine'; true ;;
    restore) [ -f "$state" ] && start; true ;;
    status)  running && echo on || echo off ;;
    *)       echo "usage: caffeine.sh on|off|restore|status" >&2; exit 2 ;;
esac
