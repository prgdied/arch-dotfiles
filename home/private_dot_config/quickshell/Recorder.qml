import QtQuick
import Quickshell

// Bar widget: blinking record icon while a recording is active.
// Right-click opens a native context menu (RecorderMenu.qml), same pattern
// as Tray.qml's right-click -> TrayMenu.qml. No more rofi in the loop.
Item {
    id: root

    required property var barWindow

    // State from the shared RecorderState singleton
    readonly property bool recording: RecorderState.recording
    readonly property bool micOn:     RecorderState.micOn

    implicitWidth:  recording ? ico.implicitWidth : 0
    implicitHeight: 26
    clip: true

    // ── Blink logic ──────────────
    property bool _blinkState: false
    Timer {
        interval: 700
        running:  root.recording
        repeat:   true
        onTriggered: root._blinkState = !root._blinkState
    }
    onRecordingChanged: if (!recording) _blinkState = false

    property color _iconColor:   theme.color5
    property real  _iconOpacity: (root.recording && root._blinkState) ? 0.25 : 1.0

    Text {
        id: ico
        anchors.centerIn: parent
        leftPadding: 4
        rightPadding: 0
        text: "\udb81\udc4b" // recording dot
        font {
            family: theme.fontMono
            pixelSize: 20
        }
        color:   root._iconColor
        opacity: root._iconOpacity
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }

    RecorderMenu {
        id: recorderMenu
        barWin: root.barWindow
        micOn:  root.micOn
        onStopRequested: Quickshell.execDetached(["bash","-c","$HOME/scripts/quickshell/record-control.sh stop"])
        onMicToggled: Quickshell.execDetached(["bash","-c","$HOME/scripts/quickshell/record-control.sh mic"])
    }

    MouseArea {
        anchors.fill:    parent
        acceptedButtons: Qt.RightButton
        cursorShape:     Qt.PointingHandCursor
        onClicked: function(mouse) {
            if (!root.recording) return
            if (recorderMenu.visible) { recorderMenu.visible = false; return }
            var pos = root.mapToItem(root.barWindow.contentItem, 0, 0)
            recorderMenu.posX = pos.x
            recorderMenu.visible = true
        }
    }

    HoverHandler {
        onHoveredChanged: {
            if (!root.recording) { tooltipBridge.show(root, false, []); return }
            var lines = [root.micOn ? "Recording · mic on" : "Recording · mic off", "Right-click: mic / stop"]
            tooltipBridge.show(root, hovered, lines)
        }
    }
}
