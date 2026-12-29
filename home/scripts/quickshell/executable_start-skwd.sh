#!/usr/bin/env bash
# Start the wallpaper daemon at login (niri's and Umbriel's config run this).
# skwd-walld survives a logout and keeps its control socket, so after logging in again every wallpaper
# change went to the old one, still pointed at the closed desktop. Stop whatever an earlier login left
# behind first (told apart by login session id), including the old bar's cava / monitor helpers.
me=${XDG_SESSION_ID:-}
session_of() { tr '\0' '\n' < "/proc/$1/environ" 2>/dev/null | sed -n 's/^XDG_SESSION_ID=//p'; }
old=()
if [[ -n $me ]]; then
    while read -r pid; do
        s=$(session_of "$pid")
        [[ -n $s && $s != "$me" ]] && old+=("$pid")
    done < <(pgrep -u "$UID" -x skwd-walld
             pgrep -u "$UID" -f '^cava -p .*/qs_cava_config$|^/usr/bin/nmcli monitor$|^gdbus monitor --system --dest org\.freedesktop\.login1')
fi
if (( ${#old[@]} )); then
    kill "${old[@]}" 2>/dev/null
    for _ in $(seq 30); do kill -0 "${old[@]}" 2>/dev/null || break; sleep 0.1; done
fi
# skwd-walld hands the wallpaper to awww right away, so wait (max 5 s) until awww-daemon answers
for _ in $(seq 50); do awww query >/dev/null 2>&1 && break; sleep 0.1; done
# Where skwd-walld is a systemd user service (laptop), restart that: it lives as long as the user is
# logged in anywhere, so it would keep drawing to the previous desktop (niri <-> Umbriel).
systemctl --user --quiet is-enabled skwd-walld.service 2>/dev/null && exec systemctl --user restart skwd-walld.service
exec skwd-walld
