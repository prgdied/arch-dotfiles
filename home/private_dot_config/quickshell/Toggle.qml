import QtQuick

// Rectangular on/off switch shared by every panel (DND, Wi-Fi/Bluetooth power,
// caffeine). Change the look here once instead of in each panel.
Rectangle {
    id: root

    property bool  checked:     false
    property color activeColor: theme.caution
    signal toggled()

    implicitWidth:  40
    implicitHeight: 20
    radius: 2
    color: root.checked
           ? Qt.rgba(root.activeColor.r, root.activeColor.g, root.activeColor.b, 0.80)
           : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.15)
    Behavior on color { ColorAnimation { duration: 160 } }

    // Square knob
    Rectangle {
        width:  parent.height - 6
        height: width
        radius: 1
        anchors.verticalCenter: parent.verticalCenter
        x: root.checked ? parent.width - width - 3 : 3
        color: theme.foreground
        Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }
}
