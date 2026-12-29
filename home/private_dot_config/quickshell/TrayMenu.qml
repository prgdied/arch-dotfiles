import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

// Right-click menu for tray icons, styled like the network/bluetooth panels:
// app name header, icons, check/radio marks, submenus (open in place, "‹ back" row).
PanelWindow {
    id: root

    property var    menuHandle: null     // the tray item's menu
    property string title:      ""       // app name shown on top
    property var    barWin:     null

    // submenu navigation: stack of entries we went into (empty = top level)
    property var stack: []
    readonly property var current: stack.length ? stack[stack.length - 1] : menuHandle

    onMenuHandleChanged: stack = []

    // An Overlay-layer window (like the other panels) so shell.qml's click catcher, which
    // closes menus on an outside click, sits underneath it. posX = tray icon's x on the bar.
    property real posX: 0
    screen:         barWin ? barWin.screen : null
    anchors { bottom: true; left: true }
    WlrLayershell.margins.left:   Math.max(4, posX - 4)
    // 4 px above the bar; the bar is taller on touch-mode screens (26 px x BAR_SCALE)
    WlrLayershell.margins.bottom: theme.barHeightFor(screen) + 4
    WlrLayershell.layer:          WlrLayer.Overlay
    WlrLayershell.exclusionMode:  ExclusionMode.Ignore
    WlrLayershell.namespace:      "quickshell-traymenu"
    color:          "transparent"
    visible:        false
    implicitWidth:  keyItem.implicitWidth
    implicitHeight: keyItem.implicitHeight

    QsMenuOpener { id: opener; menu: root.current }

    readonly property color fg: theme.foreground
    function tint(a) { return Qt.rgba(fg.r, fg.g, fg.b, a) }

    function enter(entry) { stack = stack.concat([entry]) }
    function back()       { stack = stack.slice(0, -1) }

    // closes with the panels: a click anywhere, on any monitor (OpenPanels.qml, catcher in shell.qml)
    readonly property string panelKey: "tray:" + (screen ? screen.name : "")
    Connections { target: OpenPanels; function onCloseAll(keep) { if (keep !== root.panelKey) root.visible = false } }
    Component.onDestruction: OpenPanels.set(panelKey, "", false)
    onVisibleChanged: {
        OpenPanels.set(panelKey, screen ? screen.name : "", visible)
        if (visible) { menuRect.opacity = 0; fadeIn.restart(); keyItem.forceActiveFocus() }
        else stack = []
    }

    // Item wrapper: Keys can only attach to an Item, not a Window
    Item {
        id: keyItem
        implicitWidth:  menuRect.implicitWidth
        implicitHeight: menuRect.implicitHeight
        focus: true
        Keys.onEscapePressed: root.stack.length ? root.back() : (root.visible = false)

        Rectangle {
            id: menuRect
            implicitWidth:  230        // fixed like the panels; long labels end in "…"
            implicitHeight: col.implicitHeight + 10
            color:        theme.background
            border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.4)
            border.width: 1
            radius:       5   // rofi: 5px menus, 2px items
            NumberAnimation on opacity { id: fadeIn; running: false; to: 1; duration: 120; easing.type: Easing.OutCubic }

            Column {
                id: col
                x: 5; y: 5
                width: menuRect.width - 10
                spacing: 2

                // header: app name, or the submenu we're in (click to go back)
                Rectangle {
                    width: parent.width; height: 26; radius: 2
                    visible: root.title !== "" || root.stack.length > 0
                    color: root.stack.length && headerMouse.containsMouse ? root.tint(0.12) : "transparent"
                    Text {
                        anchors { left: parent.left; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: root.stack.length ? "‹  " + root.current.text : root.title
                        elide: Text.ElideRight
                        font.family: theme.fontMain; font.pointSize: 8; font.weight: Font.Medium
                        color: root.stack.length ? theme.caution : theme.foreground
                    }
                    MouseArea { id: headerMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; enabled: root.stack.length > 0; onClicked: root.back() }
                }
                Rectangle {
                    width: parent.width; height: 1
                    visible: root.title !== "" || root.stack.length > 0
                    color: root.tint(0.08)
                }

                Repeater {
                    model: opener.children

                    delegate: Item {
                        id: row
                        required property var modelData
                        readonly property bool sep:     modelData.isSeparator
                        readonly property bool sub:     modelData.hasChildren
                        readonly property bool check:   modelData.buttonType === QsMenuButtonType.CheckBox
                        readonly property bool radio:   modelData.buttonType === QsMenuButtonType.RadioButton
                        readonly property bool checked: modelData.checkState === Qt.Checked

                        width:  col.width
                        height: sep ? 9 : 26

                        // separator: thin line like the panels' dividers
                        Rectangle {
                            visible: row.sep
                            anchors.centerIn: parent
                            width: parent.width - 12; height: 1
                            color: root.tint(0.08)
                        }

                        Rectangle {
                            visible: !row.sep
                            anchors.fill: parent
                            radius: 2
                            color: itemMouse.containsMouse ? root.tint(0.12) : "transparent"
                            opacity: modelData.enabled ? 1 : 0.4

                            IconImage {
                                id: icon
                                visible: (modelData.icon || "") !== ""
                                source: modelData.icon || ""
                                implicitSize: 14
                                anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            }
                            Text {
                                id: label
                                anchors {
                                    left: parent.left; leftMargin: icon.visible ? 30 : 8
                                    right: mark.left; rightMargin: 6
                                    verticalCenter: parent.verticalCenter
                                }
                                text: modelData.text.replace(/_(?=\S)/, "")   // strip GTK mnemonic underscores
                                elide: Text.ElideRight
                                font.family: theme.fontMain; font.pointSize: 8
                                color: (row.check || row.radio) && row.checked ? theme.caution : theme.foreground
                            }
                            // right side: ✓ for checkboxes, ●/○ for radio buttons, › for submenus
                            Text {
                                id: mark
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                text: row.sub ? "›"
                                    : row.check ? (row.checked ? "✓" : "")
                                    : row.radio ? (row.checked ? "●" : "○")
                                    : ""
                                font.family: theme.fontMono; font.pixelSize: row.sub ? 15 : 11
                                color: row.sub ? root.tint(0.5) : theme.caution
                            }
                        }

                        MouseArea {
                            id: itemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !row.sep && modelData.enabled
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (row.sub) { root.enter(modelData); return }
                                modelData.triggered()
                                root.visible = false
                            }
                        }
                    }
                }
            }
        }
    }
}
