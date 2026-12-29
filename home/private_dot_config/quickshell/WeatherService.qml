pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// One weather fetch for all bars (was one wttrbar run per monitor).
// Location: wttr.in guesses it from the public IP. To pin one on a machine, put a ZIP / city /
// "lat,lon" in ~/.config/quickshell/weather-location (first non-comment line; not in the repo).
// With a VPN on, the last location seen without it is used (scripts/quickshell/weather.sh).
Singleton {
    id: root

    property string value:   "?°"
    property string tooltip: ""
    readonly property bool loading: proc.running
    function refresh() { if (!proc.running) proc.running = true }   // right-click on the weather

    Timer {
        interval: 1800000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: proc
        command: [Quickshell.env("HOME") + "/scripts/quickshell/weather.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (d.text) root.value = String(d.text).trim() + "°"
                    root.tooltip = d.tooltip || ""
                } catch (e) {}
            }
        }
    }
}
