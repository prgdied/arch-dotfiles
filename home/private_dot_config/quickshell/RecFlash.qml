import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Small flash in the top-right corner when the controller starts / stops a recording
// (scripts/controller-record.py):  qs ipc call recflash flash on|off|error OUTPUT
// Overlay layer, so it shows over fullscreen games; click-through; fades after ~1.2 s.
PanelWindow {
    id: root
    property string recState: "on"
    property string outputName: ""
    screen: {
        for (let i = 0; i < Quickshell.screens.length; i++)
            if (Quickshell.screens[i].name === outputName) return Quickshell.screens[i]
        return Quickshell.screens[0]
    }
    anchors { top: true; right: true }
    margins { top: 14; right: 14 }
    implicitWidth: pill.width
    implicitHeight: pill.height
    color: "transparent"
    mask: Region {}
    visible: pill.opacity > 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell-recflash"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    IpcHandler {
        target: "recflash"
        function flash(what: string, output: string): void {
            root.recState = what; root.outputName = output
            pill.opacity = 1; fade.restart()
        }
    }
    Timer { id: fade; interval: 1200; onTriggered: pill.opacity = 0 }

    Rectangle {
        id: pill
        opacity: 0
        Behavior on opacity { NumberAnimation { duration: pill.opacity > 0 ? 350 : 80 } }
        width: row.implicitWidth + 20; height: row.implicitHeight + 10
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.65)
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 7
            Rectangle {   // red dot recording · grey square stopped
                width: 12; height: 12; anchors.verticalCenter: parent.verticalCenter
                radius: root.recState === "on" ? 6 : 2
                color: root.recState === "on" ? "#e53935" : root.recState === "error" ? "#ffb300" : "#bdbdbd"
            }
            Text {
                text: root.recState === "on" ? "REC" : root.recState === "error" ? "REC failed" : "Saved"
                color: "white"
                font.family: theme.fontMain
                font.pixelSize: 14
            }
        }
    }
}
