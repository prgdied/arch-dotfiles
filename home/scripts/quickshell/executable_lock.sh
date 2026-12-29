#!/bin/sh
# Lock via the quickshell lock screen (Lock.qml) from outside quickshell (niri's Super+Shift+L,
# login). At login quickshell may still be starting, so keep trying for ~10 s.
# (Idle, the power menu and suspend lock from inside quickshell: Idle.qml.)
# --if-autologin (niri startup): only lock when SDDM logged this user in
# automatically; after a normal password login an immediate lock is redundant.
#
# Success = `lock isLocked` answers "true", not the exit code of `lock lock`: quickshell's IPC exits 0
# even on "Target not found.", which is what it answers while its config is still loading (the socket
# exists ~0.3 s before the lock target does). Trusting the exit code could leave an autologin
# session unlocked (script audit 2026-12-17).
# --after-lock CMD... (wallpaper daemons at startup): run CMD once that login lock is up, so the desktop
# isn't visible before it. Starts CMD anyway after 3 s, and at once when no login lock is coming.
#
# $flag: while it exists, a starting quickshell locks as it loads (Lock.qml), before its bar shows.
flag=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/lock-at-start
login_lock_due() {
    # How this login happened. SDDM's automatic login (permanent, or once through remote-login) = lock;
    # "sddm" = the password was just typed at the login screen (also after a logout) = no lock.
    sid=$(loginctl show-user "$USER" -p Display --value 2>/dev/null)
    case $([ -n "$sid" ] && loginctl show-session "$sid" -p Service --value 2>/dev/null) in
        sddm-autologin) return 0 ;;
        sddm) return 1 ;;
    esac
    # unclear: lock if automatic login is set up for this user
    cat /etc/sddm.conf /etc/sddm.conf.d/*.conf 2>/dev/null \
        | awk -v u="$USER" '/^\[/{a=($0=="[Autologin]")} a && $0=="User="u{f=1} END{exit !f}'
}
is_locked() { [ "$(quickshell ipc call lock isLocked 2>/dev/null)" = true ]; }

if [ "$1" = --after-lock ]; then
    shift
    if login_lock_due; then
        n=0
        until is_locked || [ $n -ge 30 ]; do n=$((n + 1)); sleep 0.1; done
    fi
    exec "$@"
fi
if [ "$1" = --if-autologin ]; then
    login_lock_due || exit 0
    trap 'rm -f "$flag"' EXIT
    : > "$flag"
fi

n=0
while :; do
    quickshell ipc call lock lock >/dev/null 2>&1
    is_locked && exit 0
    n=$((n + 1))
    if [ $n -ge 100 ]; then
        echo "lock.sh: quickshell did not lock within 10 s" >&2
        notify-send -u critical -a "Lock screen" "Screen NOT locked" \
            "Quickshell's lock screen didn't answer. Lock with Super+Shift+L." 2>/dev/null
        exit 1
    fi
    sleep 0.1
done
