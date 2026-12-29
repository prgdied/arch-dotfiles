import QtQuick
import Quickshell.Services.SystemTray
import Quickshell.Widgets

Item {
    id: root
    height: 26

    required property var barWindow

    property bool trayVisible: false
    readonly property bool menuVisible: trayMenu.visible

    signal trayEntered()
    signal trayExited()
    signal menuDismissed()  // fired when menu closes so shell can restart hide timer

    onTrayVisibleChanged: {
        if (!trayVisible) trayMenu.visible = false
    }

    width: (trayVisible && trayRepeater.count > 0) ? trayRow.implicitWidth + 6 : 0
    Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.InOutQuad } }

    clip: true

    // The whole tray strip (full bar height, gaps included) counts as hover, so the tray only
    // hides once the cursor leaves it, not when it slips off an 18 px icon. Passive: icon clicks
    // still reach the MouseAreas below.
    readonly property bool hovered: stripHover.hovered
    HoverHandler {
        id: stripHover
        onHoveredChanged: hovered ? root.trayEntered() : root.trayExited()
    }

    TrayMenu {
        id: trayMenu
        barWin: root.barWindow
        onVisibleChanged: {
            if (!visible) root.menuDismissed()
        }
    }

    function closeMenu() {
        trayMenu.visible = false
    }

    Row {
        id: trayRow
        anchors.left:           parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        leftPadding: 4

        Repeater {
            id: trayRepeater
            model: SystemTray.items

            Item {
                required property SystemTrayItem modelData
                width:  18
                height: 18

                IconImage {
                    anchors.fill: parent
                    source:       modelData.icon
                }

                MouseArea {
                    anchors.fill:    parent
                    anchors.margins: -3          // covers the 6 px gaps: an easier target for a finger
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor

                    function toggleMenu() {
                        if (!modelData.hasMenu) return
                        // Toggle: close if already showing this item's menu
                        if (trayMenu.visible && trayMenu.menuHandle === modelData.menu) {
                            trayMenu.visible = false
                            return
                        }
                        var pos = mapToItem(root.barWindow.contentItem, 0, 0)
                        trayMenu.posX = pos.x
                        trayMenu.menuHandle = modelData.menu
                        trayMenu.title = modelData.tooltipTitle || modelData.title || modelData.id
                        trayMenu.visible = true
                    }
                    // mouse: left = the item's action, right (or holding left) = its menu.
                    // finger/pen (Qt-synthesized clicks): tap = menu (the tray has to be opened first, so
                    // it's not easy to hit by accident), long press = the item's action
                    onClicked: function(mouse) {
                        const touch = mouse.source !== Qt.MouseEventNotSynthesized
                        if (mouse.button === Qt.LeftButton && !touch) modelData.activate()
                        else toggleMenu()
                    }
                    pressAndHoldInterval: 450
                    onPressAndHold: function(mouse) { if (mouse.button === Qt.LeftButton) toggleMenu() }
                    // MouseArea never fires pressAndHold for touch; a TapHandler does (no click follows it)
                    TapHandler {
                        acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus
                        longPressThreshold: 0.5
                        onLongPressed: { trayMenu.visible = false; modelData.activate() }
                    }
                }
            }
        }
    }
}
