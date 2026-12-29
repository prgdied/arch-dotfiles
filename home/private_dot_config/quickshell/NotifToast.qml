import QtQuick
import Quickshell

import Quickshell.Wayland
import Quickshell.Services.Notifications

PanelWindow {
    id: root

    required property var  targetScreen
    required property var  server
    required property bool dnd
    // Hide toasts while this screen's notification center is open
    property bool centerOpen: false

    screen:  targetScreen
    visible: toastModel.count > 0 && !root.centerOpen

    anchors.top:   true
    anchors.right: true

    implicitWidth:  340
    implicitHeight: Math.max(1, toastCol.implicitHeight + 8)

    WlrLayershell.layer:         WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace:     "quickshell-toast"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    color: "transparent"

    ListModel { id: toastModel }

    // Only these may stay until handled, and only when sent as critical. Any other critical
    // notification (scripts, other apps) leaves after 10 s; it is still in the center.
    readonly property var stickyApps: ["Battery", "Timer", "Lock screen"]

    // Fed by the notification store, which only posts genuinely new content
    // (no re-posted conversations, no echoes of your own replies)
    Connections {
        target: notifState
        function onPosted(snap) {
            if (root.dnd || notifState.isQuiet(snap)) return   // quiet apps: center only
            var c = notifState.convo(snap)
            toastModel.insert(0, {
                nId:     snap.id,
                appName: c ? ("KDE Connect · " + c.source) : (snap.appName || ""),
                summary: c ? c.sender : (snap.summary || ""),
                body:    c ? c.text   : (snap.body    || ""),
                appIcon: snap.appIcon || "",
                urgency: snap.urgency,
                code:    notifState.authCode(c ? "" : snap.summary, c ? c.text : snap.body),
                link:    notifState.linkUrl(c ? "" : snap.summary, c ? c.text : snap.body),
                // Buttons for urgent notifications (e.g. the timer's Stop)
                actionsJson: snap.urgency === NotificationUrgency.Critical
                             ? JSON.stringify((snap.actions || []).filter(function(a) {
                                   return a.identifier !== "default" && a.identifier !== "inline-reply" }))
                             : "[]"
            })
            var critical = snap.urgency === NotificationUrgency.Critical
            if (!critical || root.stickyApps.indexOf(snap.appName) === -1)
                dismissTimer.createObject(root, { notifId: snap.id, interval: critical ? 10000 : 5000 })
        }
    }

    // A toast goes away when its notification does (closed by the app, or dismissed in the center),
    // which matters for the ones that stay (stickyApps): they have no timeout.
    Connections {
        target: notifState
        function onListChanged() {
            var ids = notifState.list.map(function(x) { return x.id })
            for (var i = toastModel.count - 1; i >= 0; i--)
                if (ids.indexOf(toastModel.get(i).nId) === -1) toastModel.remove(i)
        }
    }

    Component {
        id: dismissTimer
        Timer {
            property int notifId: -1
            interval: 5000
            running:  true
            onTriggered: {
                for (var i = 0; i < toastModel.count; i++) {
                    if (toastModel.get(i).nId === notifId) {
                        toastModel.remove(i)
                        break
                    }
                }
                destroy()
            }
        }
    }

    Column {
        id: toastCol
        anchors { top: parent.top; left: parent.left; right: parent.right }
        topPadding:    8
        bottomPadding: 4
        spacing:       6

        Repeater {
            model: toastModel

            Rectangle {
                id: toastCard
                required property var model
                required property int index

                width:  parent.width - 16
                x:      8
                // a code button sits closer to the bottom edge, like a footer
                readonly property var actions: JSON.parse(toastCard.model.actionsJson || "[]")
                readonly property bool hasFooter: toastCard.model.code !== "" || toastCard.model.link !== "" || actions.length > 0
                implicitHeight: toastInner.implicitHeight + (hasFooter ? 20 : 24)
                radius: 5
                clip:   true

                color: Qt.lighter(theme.background, 1.22)

                // Outline color, shared by the three edge rectangles below.
                property color outlineColor: Qt.rgba(theme.color1.r,
                                                      theme.color1.g,
                                                      theme.color1.b, 0.30)

                // Outline drawn as plain filled rectangles instead of
                // Rectangle.border. A border is an anti-aliased stroke and
                // can rasterize a hair off from a solid fill at fractional
                // scale factors — drawing every edge as a fill keeps them
                // all pixel-identical, so the accent bar can't appear to
                // poke past the top/bottom edges.
                Rectangle { // top edge
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 1
                    color:  toastCard.outlineColor
                }
                Rectangle { // bottom edge
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1
                    color:  toastCard.outlineColor
                }
                Rectangle { // right edge
                    anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                    width: 1
                    color: toastCard.outlineColor
                }

                // Accent bar — also a plain fill, flush against the left edge
                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: 4
                    color: {
                        switch (toastCard.model.urgency) {
                            case NotificationUrgency.Critical: return theme.color5
                            case NotificationUrgency.Low:      return theme.misc
                            default:                           return theme.color1
                        }
                    }
                }

                transform: Translate { x: toastCard._offset }
                property real _offset: 340
                NumberAnimation on _offset {
                    from: 340; to: 0
                    duration: 220; easing.type: Easing.OutCubic
                    running: true
                }

                opacity: toastMa.containsMouse ? 0.75 : 1.0
                Behavior on opacity { NumberAnimation { duration: 100 } }

                Column {
                    id: toastInner
                    z: 1   // above the card's click-to-dismiss area, so the code button gets its click
                    anchors {
                        left:        parent.left
                        right:       parent.right
                        top:         parent.top
                        leftMargin:  16
                        rightMargin: 10
                        topMargin:   10
                    }
                    spacing: 3

                    Row {
                        spacing: 6
                        Image {
                            // Only render as icon if it is a named icon, not a file path
                            property bool isFilePath: toastCard.model.appIcon.indexOf("file://") === 0
                                                   || toastCard.model.appIcon.indexOf("/") === 0
                            visible: toastCard.model.appIcon !== "" && !isFilePath
                            source: (!isFilePath && toastCard.model.appIcon !== "")
                                    ? ("image://icon/" + toastCard.model.appIcon) : ""
                            width: 14; height: 14
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text:           toastCard.model.appName || "Notification"
                            font.family:    theme.fontMain
                            font.pointSize: 8
                            font.weight:    Font.Medium
                            color:          theme.color1
                        }
                    }
                    Text {
                        visible:  toastCard.model.summary !== ""
                        width:    parent.width
                        text:     toastCard.model.summary
                        font.family:    theme.fontMain
                        font.pointSize: 9
                        font.weight:    Font.Medium
                        color:          theme.foreground
                        wrapMode:       Text.WordWrap
                        maximumLineCount: 2
                        elide:          Text.ElideRight
                    }
                    Text {
                        visible:  toastCard.model.body !== ""
                        width:    parent.width
                        text:     toastCard.model.body
                        font.family:    theme.fontMain
                        font.pointSize: 8
                        color:          Qt.rgba(theme.foreground.r,
                                               theme.foreground.g,
                                               theme.foreground.b, 0.65)
                        wrapMode:       Text.WordWrap
                        maximumLineCount: 2
                        elide:          Text.ElideRight
                    }
                    // Footer resting at the bottom of the card: "Copy code" for 2FA messages, and the
                    // notification's own buttons for urgent ones (timer "Stop").
                    Item {
                        visible: toastCard.hasFooter
                        width: parent.width; height: 32
                        Row {
                            anchors.bottom: parent.bottom
                            spacing: 6
                            Rectangle {
                                visible: toastCard.model.code !== ""
                                width: tCodeLbl.implicitWidth + 18; height: 22; radius: 2
                                color: tCodeMa.containsMouse
                                       ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.25)
                                       : Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.10)
                                border.width: 1
                                border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.40)
                                Text {
                                    id: tCodeLbl; anchors.centerIn: parent
                                    text: "Copy code  " + toastCard.model.code
                                    font.family: theme.fontMain; font.pointSize: 8; font.weight: Font.Medium
                                    color: theme.color1
                                }
                                MouseArea {
                                    id: tCodeMa; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { notifState.copy(toastCard.model.code, "Code", true); toastModel.remove(toastCard.index) }
                                }
                            }
                            Rectangle {
                                visible: toastCard.model.link !== ""
                                width: tLinkLbl.implicitWidth + 18; height: 22; radius: 2
                                color: tLinkMa.containsMouse
                                       ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.25)
                                       : Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.10)
                                border.width: 1
                                border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.40)
                                Text {
                                    id: tLinkLbl; anchors.centerIn: parent
                                    text: "Copy link"
                                    font.family: theme.fontMain; font.pointSize: 8; font.weight: Font.Medium
                                    color: theme.color1
                                }
                                MouseArea {
                                    id: tLinkMa; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { notifState.copy(toastCard.model.link, "Link"); toastModel.remove(toastCard.index) }
                                }
                            }
                            Repeater {
                                model: toastCard.actions
                                Rectangle {
                                    required property var modelData
                                    width: tActLbl.implicitWidth + 22; height: 22; radius: 2
                                    color: tActMa.containsMouse
                                           ? Qt.rgba(theme.color5.r, theme.color5.g, theme.color5.b, 0.28)
                                           : Qt.rgba(theme.color5.r, theme.color5.g, theme.color5.b, 0.12)
                                    border.width: 1
                                    border.color: Qt.rgba(theme.color5.r, theme.color5.g, theme.color5.b, 0.45)
                                    Text {
                                        id: tActLbl; anchors.centerIn: parent
                                        text: modelData.text
                                        font.family: theme.fontMain; font.pointSize: 8; font.weight: Font.Medium
                                        color: theme.foreground
                                    }
                                    MouseArea {
                                        id: tActMa; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            notifState.invokeAction(toastCard.model.nId, modelData.identifier)
                                            toastModel.remove(toastCard.index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                MouseArea {
                    id: toastMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape:  Qt.PointingHandCursor
                    onClicked:    toastModel.remove(toastCard.index)
                }
            }
        }
    }
}
