pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// One shared cava for every bar. Previously each bar ran its own cava and
// piped every output line (~60/s) through `echo | sed`, i.e. ~180 process
// spawns per second on three monitors. The digit -> block mapping is done
// here in JS instead.
Singleton {
    id: root

    property string bars: ""
    readonly property var _blocks: ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]

    Process {
        id: cavaProc
        command: ["bash", "-c",
            "c=\"${XDG_RUNTIME_DIR:-/tmp}/qs_cava_config\"; printf '[general]\\nbars = 12\\nframerate = 30\\nsleep_timer = 5\\n[output]\\nmethod = raw\\nraw_target = /dev/stdout\\n" +
            "data_format = ascii\\nascii_max_range = 7\\n' > \"$c\"; " +
            "exec cava -p \"$c\""]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                var out = ""
                for (var i = 0; i < line.length; i++) {
                    var d = line.charCodeAt(i) - 48          // '0'..'7'
                    if (d >= 0 && d <= 7) out += root._blocks[d]
                }
                if (out !== "") root.bars = out
            }
        }
        onRunningChanged: if (!running) { root.bars = ""; restart.restart() }
    }

    // Small delay at startup (PipeWire may not be ready yet) and on crashes
    Timer { id: restart; interval: 3000; onTriggered: cavaProc.running = true }
    Component.onCompleted: startDelay.start()
    Timer { id: startDelay; interval: 800; onTriggered: cavaProc.running = true }
}
