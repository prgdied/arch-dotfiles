pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Shared connection status for every bar's network icon (was one nmcli poll
// per bar).
Singleton {
    id: root

    property bool   online:   false
    property bool   wifi:     false
    property int    strength: 0
    property string ssid:     ""

    // Refresh when NetworkManager reports a change (one idle `nmcli monitor`), plus a slow poll:
    // every 15 s on Wi-Fi (signal strength has no event), every 60 s otherwise. Was every 3 s.
    function refresh() { netProc.running = false; netProc.running = true }
    Process {
        id: monitor
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser { onRead: function(line) { settle.restart() } }
        onRunningChanged: if (!running) monitorRestart.restart()     // NM restarted / not up yet
    }
    Timer { id: monitorRestart; interval: 10000; onTriggered: monitor.running = true }
    Timer { id: settle; interval: 400; onTriggered: root.refresh() }    // a burst of events -> one check
    Timer {
        interval: root.wifi ? 15000 : 60000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: netProc
        command: ["bash", "-c", "T=$(nmcli -t -f TYPE,STATE dev 2>/dev/null | awk -F: '$2==\"connected\" && ($1==\"wifi\" || $1==\"ethernet\") {print $1; exit}'); if [ \"$T\" = \"wifi\" ]; then echo wifi; nmcli -t -f ACTIVE,SIGNAL,SSID dev wifi 2>/dev/null | awk -F: '/^yes/{print $2; print $3; exit}'; elif [ \"$T\" = \"ethernet\" ]; then echo ethernet; else echo disconnected; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.split("\n").map(function(s) { return s.trim() })
                if (l[0] === "wifi") {
                    root.online = true; root.wifi = true
                    root.strength = parseInt(l[1]) || 0
                    root.ssid = l[2] || ""
                } else {
                    root.online = (l[0] === "ethernet"); root.wifi = false
                    root.strength = 0; root.ssid = ""
                }
            }
        }
    }
}
