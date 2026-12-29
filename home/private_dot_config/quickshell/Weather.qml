import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root
    implicitWidth:  wText.implicitWidth + 6
    implicitHeight: 26
    // Data from the shared WeatherService singleton
    readonly property string _val:     WeatherService.value
    readonly property string _tooltip: WeatherService.tooltip

    Text {
        id: wText
        anchors.centerIn: parent
        rightPadding: 3
        text:           root._val
        font.family:    theme.fontMain
        font.pointSize: 11
        font.bold:      true
        color:          theme.color1
        opacity:        WeatherService.loading ? 0.4 : 1
        Behavior on opacity { NumberAnimation { duration: 150 } }
        verticalAlignment: Text.AlignVCenter
    }

    HoverHandler {
        onHoveredChanged: {
            if (hovered && root._tooltip) {
                // Split preserving blank lines — blank lines become a single space
                // so they render as visible gaps between day sections
                var lines = root._tooltip.split("\n").map(function(l) {
                    return l === "" ? " " : l
                })
                tooltipBridge.show(root, true, lines)
            } else {
                tooltipBridge.show(root, false, [])
            }
        }
    }

    Process { id: astroProc; running: false; command: [Quickshell.env("HOME") + "/scripts/rofi/Astroterm"] }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        // left: Astroterm | right: fetch the weather again (the number dims while it loads)
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) { WeatherService.refresh(); return }
            astroProc.running = false; astroProc.running = true
        }
    }
}
