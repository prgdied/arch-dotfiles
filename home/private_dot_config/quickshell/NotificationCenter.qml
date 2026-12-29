import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    required property var  targetScreen
    required property bool isOpen
    required property var  notifList
    required property bool dnd
    signal requestClose
    signal dndToggled
    signal clearAll
    signal dismissId(int id)

    screen: targetScreen

    anchors.left:  true
    anchors.right: true
    anchors.top:   true
    implicitHeight: root.targetScreen ? root.targetScreen.height - theme.barHeightFor(root.targetScreen) : 0

    WlrLayershell.layer:         WlrLayer.Overlay
    WlrLayershell.keyboardFocus: PanelKeyboard.typing && root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace:     "quickshell-notif-center"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    color: "transparent"
    visible: root.isOpen || closingTimer.running

    property int  panelWidth: 380
    property real slideX:     panelWidth

    Timer { id: closingTimer; interval: 230; repeat: false }

    onIsOpenChanged: {
        if (!isOpen) PanelKeyboard.typing = false
        if (isOpen) { slideX = panelWidth; openAnim.start() }
        else        { closingTimer.restart(); closeAnim.start(); panel.forceActiveFocus() }
    }

    NumberAnimation {
        id: openAnim; target: root; property: "slideX"
        from: panelWidth; to: 0; duration: 250; easing.type: Easing.OutCubic
    }
    NumberAnimation {
        id: closeAnim; target: root; property: "slideX"
        from: 0; to: panelWidth; duration: 220; easing.type: Easing.InCubic
    }

    // a reply being typed: the on-screen keyboard sits left of the center (PanelKeyboard.avoidRight)
    Binding {
        target: PanelKeyboard; property: "avoidScreen"
        when: root.isOpen && PanelKeyboard.typing && !!root.targetScreen
        value: root.targetScreen ? root.targetScreen.name : ""
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: PanelKeyboard; property: "avoidRight"
        when: root.isOpen && PanelKeyboard.typing
        value: root.panelWidth + 8
        restoreMode: Binding.RestoreBindingOrValue
    }

    MouseArea {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: panel.left }
        enabled: root.isOpen
        onClicked: (mouse) => { if (!PanelKeyboard.inOsk(root.targetScreen, mapToItem(null, mouse.x, mouse.y).x, mapToItem(null, mouse.x, mouse.y).y)) root.requestClose() }
    }

    Rectangle {
        id: panel
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: root.panelWidth + 1
        transform: Translate { x: root.slideX }
        color: theme.background
        clip: true

        Rectangle {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: 1
            color: Qt.rgba(theme.color1.r,
                           theme.color1.g,
                           theme.color1.b, 0.20)
        }

        MouseArea { anchors.fill: parent }

        // ── Header ────────────────────────────────────────────────────────────
        Rectangle {
            id: header
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: 50; color: "transparent"
            Rectangle {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: 1
                color: Qt.rgba(theme.foreground.r,theme.foreground.g,theme.foreground.b,0.08)
            }
            Text {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 18; text: "Notifications"
                font.family: theme.fontMain; font.pointSize: 10
                font.weight: Font.Medium; color: theme.foreground
            }
            Rectangle {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 18
                width: clearLbl.implicitWidth + 18; height: 24; radius: 2
                color: clearMa.containsMouse
                       ? Qt.rgba(theme.color5.r,theme.color5.g,theme.color5.b,0.22)
                       : Qt.rgba(theme.color5.r,theme.color5.g,theme.color5.b,0.10)
                border.color: Qt.rgba(theme.color5.r,theme.color5.g,theme.color5.b,0.35)
                border.width: 1
                Behavior on color { ColorAnimation { duration: 120 } }
                Text { id: clearLbl; anchors.centerIn: parent; text: "Clear All"
                       font.family: theme.fontMain; font.pointSize: 8
                       color: theme.color5 }
                MouseArea { id: clearMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; onClicked: root.clearAll() }
            }
        }

        // ── DND row ───────────────────────────────────────────────────────────
        Rectangle {
            id: dndRow
            anchors { top: header.bottom; left: parent.left; right: parent.right }
            height: 44; color: "transparent"
            Rectangle {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: 1
                color: Qt.rgba(theme.foreground.r,theme.foreground.g,theme.foreground.b,0.08)
            }
            Text {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 18; text: "Do Not Disturb"
                font.family: theme.fontMain; font.pointSize: 9
                color: theme.foreground
            }
            Toggle {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 20
                checked: root.dnd
                onToggled: root.dndToggled()
            }
        }

        // ── Notification list ─────────────────────────────────────────────────
        Item {
            anchors { top: dndRow.bottom; bottom: parent.bottom
                      left: parent.left; right: parent.right }

            Column {
                anchors.centerIn: parent; spacing: 10
                visible: !root.notifList || root.notifList.length === 0
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "\uDB80\uDC9C"; font.family: theme.fontMono
                    font.pixelSize: 32
                    color: Qt.rgba(theme.foreground.r,theme.foreground.g,theme.foreground.b,0.18)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "No notifications"; font.family: theme.fontMain
                    font.pointSize: 9
                    color: Qt.rgba(theme.foreground.r,theme.foreground.g,theme.foreground.b,0.25)
                }
            }

            ScrollView {
                anchors.fill: parent; anchors.topMargin: 4; anchors.bottomMargin: 4
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical.policy:   ScrollBar.AsNeeded

                Column {
                    width: root.panelWidth; spacing: 0

                    // Group notifications by appName, show top one expanded,
                    // rest as a collapsed stack peek behind it
                    Repeater {
                        model: _buildGroups(root.notifList)

                        delegate: NotifGroup {
                            required property var modelData
                            groupData:  modelData
                            cardWidth:  root.panelWidth - 4
                            onDismissId: function(id) { root.dismissId(id) }
                            onDismissAll: function(appName) {
                                notifState.dismissMany(modelData.items.map(function(x) { return x.id }))
                            }
                        }
                    }
                }
            }
        }
    }

    // Build grouped model: array of { appName, items: [...notifData] }
    // Items are in order newest-first within each group.
    // Groups are ordered by their most recent notification.
    function _buildGroups(list) {
        if (!list || list.length === 0) return []
        var groups = []
        var groupMap = {}
        for (var i = 0; i < list.length; i++) {
            var item = list[i]
            var key  = notifState.groupKey(item)
            if (groupMap[key] === undefined) {
                var c = notifState.convo(item)
                groupMap[key] = groups.length
                // appName is the group's display title: the sender for
                // mirrored conversations, otherwise the app
                groups.push({ appName: c ? c.sender : (item.appName || "Unknown"), items: [] })
            }
            groups[groupMap[key]].items.push(item)
        }
        return groups
    }
}
