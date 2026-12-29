import QtQuick
import Quickshell

// Display only; the single shared cava lives in CavaService.qml

Item {
    id: root
    implicitWidth:  200
    implicitHeight: 26

	signal toggleMediaCenter()

    Text {
        z: 1
        anchors.centerIn: parent
        text:             CavaService.bars
        font.family:      theme.fontMono
        font.pixelSize:   18
        color:            theme.color1
        verticalAlignment: Text.AlignVCenter
    }

    MouseArea {
        z: 0
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: function(mouse) {
            if (mouse.button === Qt.LeftButton)
                root.toggleMediaCenter()
            else if (mouse.button === Qt.RightButton)
                // same as the mute keys: toggles the default mic and shows the OSD (Quickshell sees no
                // mute events for EasyEffects' virtual mic, so the popup has to be told)
                Quickshell.execDetached([Quickshell.env("HOME") + "/scripts/quickshell/mic-mute.sh"])
            else if (mouse.button === Qt.MiddleButton)
                Quickshell.execDetached(["foot","cava"])
        }
        onWheel: function(wheel) {
            if (wheel.angleDelta.y > 0)
                Quickshell.execDetached(["playerctl","next"])
            else
                Quickshell.execDetached(["playerctl","previous"])
        }
    }
}
