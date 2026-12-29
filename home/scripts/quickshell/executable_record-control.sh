#!/bin/bash
# The recording bar's right-click menu: mic (on/off) and stop.
# No pause: wf-recorder (0.6) can't pause, and the SIGUSR1 the old Pause sent killed it and left an
# unplayable file (script audit 2026-12-17).
set -euo pipefail

STATE_DIR="$HOME/.cache/recording"

teardown_audio() {
    for f in audio_mic_mod audio_sys_mod audio_sink_mod; do
        if [[ -f "$STATE_DIR/$f" ]]; then
            pactl unload-module "$(cat "$STATE_DIR/$f")" 2>/dev/null || true
            rm -f "$STATE_DIR/$f"
        fi
    done
}

cleanup_stale_state() {
    teardown_audio
    rm -f "$STATE_DIR/pid" "$STATE_DIR/paused" "$STATE_DIR/outfile"   # paused: left by older versions
}

if [[ ! -f "$STATE_DIR/pid" ]]; then
    notify-send "Recording" "No active recording"
    exit 1
fi

PID=$(cat "$STATE_DIR/pid")

if ! kill -0 "$PID" 2>/dev/null; then
    cleanup_stale_state
    notify-send "Recording" "No active recording"
    exit 1
fi

case "${1:-}" in
    mic)
        if [[ -f "$STATE_DIR/audio_mic_mod" ]]; then
            # mic is currently feeding the recording — unload its loopback to mute it
            pactl unload-module "$(cat "$STATE_DIR/audio_mic_mod")" 2>/dev/null || true
            rm -f "$STATE_DIR/audio_mic_mod"
            notify-send "Recording" "Mic off"
        else
            # mic is currently muted — reload the loopback to bring it back
            NEWMOD=$(pactl load-module module-loopback source=@DEFAULT_SOURCE@ sink=recording_combined)
            echo "$NEWMOD" > "$STATE_DIR/audio_mic_mod"
            notify-send "Recording" "Mic on"
        fi
        ;;
    stop)
        OUTFILE=$(cat "$STATE_DIR/outfile" 2>/dev/null || echo "unknown")
        kill -SIGINT "$PID"
        # give wf-recorder a moment to finalize the mp4 before we clean up state
        sleep 1
        cleanup_stale_state
        notify-send "Recording stopped" "Saved to $OUTFILE"
        ;;
    *)
        echo "Usage: $0 {mic|stop}"
        exit 1
        ;;
esac
