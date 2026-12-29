pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Shared screen-recording state for every bar's recorder icon (was one bash
// poll per second per monitor).
Singleton {
    id: root

    property bool recording: false
    property bool micOn:     false   // recordings start with the mic off

    // Cheap check first: read the pid file in-process (no bash) every second; only while it
    // exists (a recording, or a stale file) does the full check run.
    FileView {
        id: pidFile
        path: Quickshell.env("HOME") + "/.cache/recording/pid"
        blockLoading: true; printErrors: false
    }
    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            pidFile.reload()
            if (pidFile.text().trim() === "") { root.recording = false; root.micOn = false; return }
            if (!poll.running) poll.running = true
        }
    }

    Process {
        id: poll
        command: ["bash", "-c",
            "STATE=\"$HOME/.cache/recording\"; " +
            "if [[ -f \"$STATE/pid\" ]] && kill -0 \"$(cat \"$STATE/pid\")\" 2>/dev/null; then " +
            "  echo recording; " +
            "  if [[ -f \"$STATE/audio_mic_mod\" ]]; then echo true; else echo false; fi; " +
            "else echo idle; echo false; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.split("\n").map(function(s) { return s.trim() })
                root.recording = l[0] === "recording"
                root.micOn     = l[1] === "true"
            }
        }
    }
}
