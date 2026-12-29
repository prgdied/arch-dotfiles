import QtQuick
import Quickshell
import Quickshell.Wayland

// Native right-click context menu for the recording indicator.
// Structurally mirrors TrayMenu.qml, but with fixed actions (mic on/off, stop) instead of
// a QsMenuOpener-driven list, since this isn't a DBus tray menu.
PanelWindow {
    id: root

    property var barWin: null
    property bool micOn:  false

    signal stopRequested()
    signal micToggled()

    color:          "transparent"
    visible:        false
    implicitWidth:  keyItem.implicitWidth
    implicitHeight: keyItem.implicitHeight

    // Overlay window like TrayMenu.qml (a popup of the bar opens under the windows in Umbriel).
    // posX = the icon's x on the bar.
    property real posX: 0
    screen: barWin ? barWin.screen : null
    anchors { bottom: true; left: true }
    WlrLayershell.margins.left:   Math.max(0, Math.min(posX, (barWin ? barWin.width : 1e9) - implicitWidth))
    WlrLayershell.margins.bottom: theme.barHeightFor(screen) + 2
    WlrLayershell.layer:          WlrLayer.Overlay
    WlrLayershell.exclusionMode:  ExclusionMode.Ignore
    WlrLayershell.namespace:      "quickshell-recordermenu"

    // closes with the panels: a click anywhere, on any monitor (OpenPanels.qml, catcher in shell.qml)
    readonly property string panelKey: "recorder:" + (screen ? screen.name : "")
    Connections { target: OpenPanels; function onCloseAll(keep) { if (keep !== root.panelKey) root.visible = false } }
    Component.onDestruction: OpenPanels.set(panelKey, "", false)
    onVisibleChanged: {
        OpenPanels.set(panelKey, screen ? screen.name : "", visible)
        if (visible) keyItem.forceActiveFocus()
    }

    // Item wrapper needed because Keys can only attach to Item, not Window
    Item {
        id: keyItem
        implicitWidth:  menuRect.implicitWidth  + 2
        implicitHeight: menuRect.implicitHeight + 2
        focus: true

        Keys.onEscapePressed: root.visible = false

        Rectangle {
            id: menuRect
            x: 1
            y: 1
            color:        theme.background
            border.color: theme.caution
            border.width: 1
            radius:       5
            implicitWidth:  col.implicitWidth  + 2
            implicitHeight: col.implicitHeight + 2

            Column {
                id: col
                anchors.top:     parent.top
                anchors.left:    parent.left
                anchors.margins: 1
                spacing: 0

                Repeater {
                    model: [
                        { label: root.micOn ? "Turn Mic Off" : "Turn Mic On", action: "mic" },
                        { label: "Stop Recording",                 action: "stop"   }
                    ]

                    delegate: Item {
                        required property var modelData
                        implicitWidth:  Math.max(150, label.implicitWidth + 24)
                        implicitHeight: 22

                        Rectangle {
                            anchors.fill: parent
                            color: itemMouse.containsMouse
                                     ? Qt.lighter(theme.background, 1.5)
                                     : "transparent"
                            radius: 2

                            Text {
                                id: label
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left:           parent.left
                                anchors.leftMargin:     10
                                text:           modelData.label
                                color:          theme.foreground
                                font.family:    theme.fontMain
                                font.pointSize: 9
                            }
                        }

                        MouseArea {
                            id: itemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.action === "mic") root.micToggled()
                                else                                 root.stopRequested()
                                root.visible = false
                            }
                        }
                    }
                }
            }
        }
    }
}
