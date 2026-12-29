#!/usr/bin/env bash
# Toggle the default mic's mute and show the quickshell OSD.
# The OSD normally reacts to PipeWire by itself, but Quickshell gives no audio/mute info for
# virtual sources such as EasyEffects' "Easy Effects Source" (Audio/Source/Virtual), so with mic
# cleanup on, the "Mic Muted" popup never appeared. This tells it directly.
wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle
out=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@)                 # e.g. "Volume: 1.00 [MUTED]"
vol=$(awk '{printf "%d", $2 * 100}' <<< "$out")
[[ $out == *MUTED* ]] && muted=true || muted=false
qs ipc call osd updateMute mic "$muted" "${vol:-0}" >/dev/null 2>&1
