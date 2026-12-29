import QtQuick

Item {
    id: root
    property int pad: 4   // extra width around the glyph (the portrait bar uses less)
    implicitWidth:  bellText.implicitWidth + pad
    implicitHeight: 26

    required property int  notifCount
    required property bool dnd
    required property bool centerOpen
    signal toggleCenter
    signal toggleDnd

    readonly property bool _has: root.notifCount > 0

    Text {
        id: bellText
        anchors.centerIn: parent
        // even padding (was 6 on the right only: lopsided gaps next to the bar spacers)
        leftPadding: 2
        rightPadding: 2
        // \uDB82\uDE91  nf-md-bell_off         — DND active
        // \uDB80\uDD78  nf-md-bell_badge        — has notifications (dot built into glyph)
        // \uDB80\uDC9C  nf-md-bell_outline      — empty / default
        text: root.dnd  ? "\uDB82\uDE91"
            : root._has ? "\uDB80\uDD78"
                        : "\uDB80\uDC9C"
        font.family:    theme.fontMono
        font.pixelSize: 15
        color: root.dnd
               ? Qt.rgba(theme.foreground.r,
                         theme.foreground.g,
                         theme.foreground.b, 0.45)
               : root._has ? theme.caution
                           : theme.color1
        verticalAlignment: Text.AlignVCenter
    }

    // do not disturb with notifications waiting: a dot on the crossed-out bell (no such glyph in the font)
    Rectangle {
        visible: root.dnd && root._has
        width: 7; height: 7; radius: 3.5
        x: bellText.x + bellText.width - 2 - width
        y: bellText.y + 3
        color: theme.caution
        border.width: 1; border.color: theme.background   // keeps it apart from the bell
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
                root.toggleDnd()
            } else {
                // Always emit toggle — if center is open this closes it,
                // if closed this opens it. Passing centerOpen lets shell.qml
                // also respond correctly regardless of focus state.
                root.toggleCenter()
            }
        }
    }

    LiveTip {
        lines: [
            root.dnd   ? ("Do not disturb" + (root._has ? " (" + root.notifCount + " waiting)" : "")) :
            root._has  ? (root.notifCount + " notification"
                          + (root.notifCount === 1 ? "" : "s")) :
                         "No notifications"
        ]
    }
}
