import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: osdWindow

    required property var targetScreen
    screen: targetScreen

    anchors {
        bottom: true
        left:   true
        right:  true
    }
    implicitHeight: 86

    WlrLayershell.layer:         WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace:     "quickshell-osd"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    color: "transparent"
    visible: contentWrapper.opacity > 0
    // Click-through: the OSD window covers the bottom of the screen (incl. the
    // bar), so without an empty input mask it ate clicks until it faded out.
    mask: Region {}

    // Display only: state + IPC live in the OsdState singleton
    readonly property string osdIcon:  OsdState.icon
    readonly property int    osdValue: OsdState.value
    readonly property string osdLabel: OsdState.label

    // Only pop up on the monitor niri has focused (falls back to all screens)
    readonly property bool isFocusedScreen: {
        var ws = niriIpc.workspaces || []
        for (var i = 0; i < ws.length; i++)
            if (ws[i].is_focused) return ws[i].output === (targetScreen ? targetScreen.name : "")
        return true
    }

    Timer {
        id: hideTimer
        interval: 1800
        repeat: false
        onTriggered: contentWrapper.opacity = 0
    }

    Connections {
        target: OsdState
        function onSeqChanged() {
            if (!osdWindow.isFocusedScreen) return
            contentWrapper.opacity = 1.0
            hideTimer.restart()
        }
    }

    // ── Visual Layout Wrapper ────────────────────────────────────────────────
    Item {
        id: contentWrapper
        anchors.fill: parent
        opacity: 0
        Behavior on opacity { NumberAnimation { duration: 150 } }

        Rectangle {
            id: container
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 36
            width: osdWindow.osdValue < 0 ? 470 : 300
            height: 50
            radius: 5 
            color: theme.background
            border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.3)
            border.width: 1

            Row {
                id: contentRow
                anchors.fill: parent
                
                // Adjusted margins to correctly center the content block
                anchors.leftMargin: 12 
                anchors.rightMargin: 18 
                spacing: 12

                Text {
                    text: osdWindow.osdIcon
                    font.family: theme.fontMono
                    font.pixelSize: 18
                    color: theme.color1
                    width: 24
                    horizontalAlignment: Text.AlignHCenter
                    anchors.verticalCenter: parent.verticalCenter
                    
                    // Nudges the muted mic icon left without affecting the layout flow
                    transform: Translate {
                        x: osdWindow.osdIcon === "\uF131" ? -4 : 0
                    }
                }

                Column {
                    id: barColumn
                    width: contentRow.width - 36
                    spacing: 4
                    anchors.verticalCenter: parent.verticalCenter

                    Row {
                        width: parent.width
                        
                        Text {
                            id: labelText
                            text: osdWindow.osdLabel
                            font.family: theme.fontMain
                            font.pointSize: 9
                            color: theme.foreground
                        }
                        
                        Item { 
                            width: barColumn.width - labelText.implicitWidth - valueText.implicitWidth
                            height: 1 
                        }
                        
                        Text {
                            id: valueText
                            text: osdWindow.osdValue < 0 ? "" : osdWindow.osdValue + "%"
                            font.family: theme.fontMain
                            font.pointSize: 9
                            color: theme.foreground
                        }
                    }

                    Text {   // value -1: a line of text instead of the bar
                        visible: osdWindow.osdValue < 0
                        width: parent.width
                        elide: Text.ElideRight
                        text: OsdState.sub
                        font.family: theme.fontMain
                        font.pointSize: 8
                        color: theme.color4
                    }

                    Rectangle {
                        visible: osdWindow.osdValue >= 0
                        width: parent.width
                        height: 5
                        radius: 2
                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.1)

                        Rectangle {
                            height: parent.height
                            width: parent.width * Math.min(1, osdWindow.osdValue / 100)
                            radius: 2
                            color: theme.color1

                            Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
                        }
                    }
                }
            }
        }
    }
}
