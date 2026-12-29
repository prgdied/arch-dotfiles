import QtQuick
import Quickshell

// Bar widget: shield icon, only there while a VPN is on (like the recorder icon). State: VpnState.qml.
// Right-click: menu (VpnMenu.qml) to show the current location or switch the VPN off.
Item {
    id: root
    required property var barWindow
    visible: VpnState.active
    implicitWidth:  VpnState.active ? ico.implicitWidth : 0
    implicitHeight: 26

    Text {
        id: ico
        anchors.centerIn: parent
        leftPadding: 4
        text: "\uDB82\uDD9D"        // nf-md-shield_lock
        font.family:    theme.fontMono
        font.pixelSize: 15
        color:          theme.misc
    }

    function run(action) {
        const script = Quickshell.env("HOME") + "/scripts/rofi/VPN Exit Node"
        if (action === "where")                  Quickshell.execDetached([script, "where"])
        else if (VpnState.kind === "tailscale")  Quickshell.execDetached([script, "off"])
        else if (VpnState.kind === "pia")        Quickshell.execDetached(["piactl", "disconnect"])
        else if (VpnState.kind === "nm")         Quickshell.execDetached(["nmcli", "con", "down", "uuid", VpnState.uuid])
    }

    VpnMenu {
        id: menu
        barWin:  root.barWindow
        canStop: VpnState.kind !== ""
        onPicked: action => root.run(action)
    }
    onVisibleChanged: if (!visible) menu.visible = false

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (menu.visible) { menu.visible = false; return }
            menu.posX = root.mapToItem(root.barWindow.contentItem, 0, 0).x
            menu.visible = true
        }
    }

    HoverHandler {
        onHoveredChanged: tooltipBridge.show(root, hovered && VpnState.active,
            ["VPN on: " + VpnState.name].concat(VpnState.detail ? [VpnState.detail] : []))
    }
}
