import QtQuick

// Groups notifications from the same app.
// Collapsed: top card visible, extra cards peek from below.
// Click the peek strip to expand all.
Column {
    id: root
    required property var groupData   // { appName, items: [notifData] }
    property int  cardWidth: 376
    property bool expanded:  false
    signal dismissId(int id)
    signal dismissAll(string appName)

    readonly property int itemCount: groupData ? groupData.items.length : 0
    readonly property int peekCount: Math.min(itemCount - 1, 2)  // up to 2 peek slivers

    width:   cardWidth
    spacing: 0

    // ── Group header (shown in both collapsed and expanded when multiple) ──────
    Rectangle {
        visible: root.peekCount > 0 && !root.expanded
        width: parent.width - 10; x: 5
        height: 28; radius: 2
        color: Qt.rgba(theme.color1.r,
                       theme.color1.g,
                       theme.color1.b, 0.08)
        Row {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 12; spacing: 8
            Text {
                text: root.groupData ? (root.groupData.appName || "Notifications") : ""
                font.family: theme.fontMain; font.pointSize: 8
                font.weight: Font.Medium; color: theme.color1
                anchors.verticalCenter: parent.verticalCenter
            }
            Rectangle {
                width: hdrCnt.implicitWidth + 8; height: 16; radius: 8
                color: theme.color1; anchors.verticalCenter: parent.verticalCenter
                Text {
                    id: hdrCnt; anchors.centerIn: parent
                    text: root.itemCount.toString()
                    font.family: theme.fontMain; font.pixelSize: 9
                    font.weight: Font.Bold; color: theme.background
                }
            }
        }
        Text {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            anchors.rightMargin: 12; text: "▼"; font.pixelSize: 9
            color: Qt.rgba(theme.foreground.r,
                           theme.foreground.g,
                           theme.foreground.b, 0.45)
        }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = true
        }
    }

    // ── Collapsed view ────────────────────────────────────────────────────────
    Item {
        id: collapsedView
        visible: !root.expanded
        width:   parent.width
        // Height = top card + small peek strip at bottom
        height:  topCard.height + (root.peekCount > 0 ? 8 : 0)

        // Peek slivers — anchored to bottom of collapsedView, behind the top card
        Repeater {
            model: root.peekCount
            Rectangle {
                required property int index
                property int depth: index + 1
                anchors.bottom: parent.bottom
                anchors.left:   parent.left
                anchors.right:  parent.right
                anchors.leftMargin:  5 + depth * 4
                anchors.rightMargin: 5 + depth * 4
                anchors.bottomMargin: 0
                height: 20   // just a visible sliver at the bottom
                radius: 5
                color:  Qt.lighter(theme.background, 1.18 - depth * 0.04)
                opacity: 1.0 - depth * 0.20
                z: root.peekCount - depth
            }
        }

        // Top (newest) card — always on top via z
        NotifCard {
            id: topCard
            anchors { left: parent.left; right: parent.right; top: parent.top }
            notifData:  root.groupData.items[0]
            cardWidth:  root.cardWidth
            onDismiss:  root.dismissId(root.groupData.items[0].id)
            z: root.peekCount + 1
        }

        // Invisible click area over the peek slivers to expand
        MouseArea {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: root.peekCount * 5 + 10
            visible: root.peekCount > 0
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = true
        }
    }

    // ── Expanded view ─────────────────────────────────────────────────────────
    Column {
        visible: root.expanded
        width:   parent.width
        spacing: 0

        // App group header
        Rectangle {
            width: parent.width - 10; x: 5
            height: 30; radius: 2
            color: Qt.rgba(theme.color1.r,
                           theme.color1.g,
                           theme.color1.b, 0.08)
            Row {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 12; spacing: 8
                Text {
                    text: root.groupData ? (root.groupData.appName || "Notifications") : ""
                    font.family: theme.fontMain; font.pointSize: 8
                    font.weight: Font.Medium; color: theme.color1
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle {
                    width: cntLbl.implicitWidth + 8; height: 16; radius: 8
                    color: theme.color1; anchors.verticalCenter: parent.verticalCenter
                    Text {
                        id: cntLbl; anchors.centerIn: parent
                        text: root.itemCount.toString()
                        font.family: theme.fontMain; font.pixelSize: 9
                        font.weight: Font.Bold; color: theme.background
                    }
                }
            }
            // Collapse chevron
            Text {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 12; text: "▲"; font.pixelSize: 9
                color: Qt.rgba(theme.foreground.r,
                               theme.foreground.g,
                               theme.foreground.b, 0.45)
            }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: root.expanded = false
            }
        }

        // All notification cards
        Repeater {
            model: root.itemCount
            NotifCard {
                required property int index
                notifData:  root.groupData.items[index]
                cardWidth:  root.cardWidth
                onDismiss:  root.dismissId(root.groupData.items[index].id)
            }
        }

        // Clear all row
        Rectangle {
            visible: root.itemCount > 1
            width: parent.width - 10; x: 5; height: 28; radius: 2
            color: clrMa.containsMouse
                   ? Qt.rgba(theme.color5.r,theme.color5.g,theme.color5.b,0.15)
                   : Qt.rgba(theme.color5.r,theme.color5.g,theme.color5.b,0.06)
            Behavior on color { ColorAnimation { duration: 100 } }
            Text {
                anchors.centerIn: parent
                text: "Clear all " + (root.groupData ? root.groupData.appName : "")
                font.family: theme.fontMain; font.pointSize: 8
                color: Qt.rgba(theme.color5.r,theme.color5.g,theme.color5.b,0.80)
            }
            MouseArea {
                id: clrMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { root.expanded = false; root.dismissAll(root.groupData.appName) }
            }
        }
    }
}
