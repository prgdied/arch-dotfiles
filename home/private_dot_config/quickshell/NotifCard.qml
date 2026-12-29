import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications

Item {
    id: root
    required property var notifData
    property int cardWidth: 376
    property bool expanded: false
    property bool bodyTruncated: bodyEdit.contentHeight > bodyMetrics.lineSpacing * 4 + 1
    // Mirrored phone conversation (KDE Connect "Sender: text"), or null
    readonly property var convo: notifState.convo(root.notifData)
    // Buttons / reply box exist -> they're tucked behind "Show more"
    readonly property bool hasExtras: !!root.notifData && (root.notifData.hasInlineReply
        || root.notifData.actions.some(function(a) {
               return a.identifier !== "default"
                      && !(root.notifData.hasInlineReply && a.identifier === "inline-reply") }))
    // Urgent notifications (timer/alarm "Stop") show their buttons right away, not behind "Show more"
    readonly property bool urgent: !!root.notifData && root.notifData.urgency === NotificationUrgency.Critical
    readonly property bool expandable: root.bodyTruncated || (root.hasExtras && !root.urgent)
    // One-time / 2FA code in the text, if any → "Copy code" button
    readonly property string code: !root.notifData ? ""
        : notifState.authCode(root.convo ? "" : root.notifData.summary,
                              root.convo ? root.convo.text : root.notifData.body)
    // First web link in the text, if any → "Copy link" button
    readonly property string link: !root.notifData ? ""
        : notifState.linkUrl(root.convo ? "" : root.notifData.summary,
                             root.convo ? root.convo.text : root.notifData.body)
    property string copiedMsg: ""
    function copyOut(text, what, sensitive) {
        notifState.copy(text, what, sensitive)
        root.copiedMsg = what + " copied \u2713"; copiedTimer.restart()
    }
    Timer { id: copiedTimer; interval: 1800; onTriggered: root.copiedMsg = "" }
    // Selecting text copies it once the selection settles (the panel has no keyboard for Ctrl+C)
    Timer {
        id: selCopy
        property var src: null
        interval: 450
        onTriggered: if (src && src.selectedText !== "") root.copyOut(src.selectedText, "Text")
    }
    signal dismiss

    width:  cardWidth
    height: card.implicitHeight + 8

    // ── Full-screen image viewer ──────────────────────────────────────────────
    PanelWindow {
        id: imageViewer
        visible: false
        anchors.left: true; anchors.right: true
        anchors.top:  true; anchors.bottom: true
        WlrLayershell.layer:         WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace:     "quickshell-imgviewer"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.85)
            MouseArea { anchors.fill: parent; onClicked: imageViewer.visible = false }
            Image {
                anchors.centerIn: parent
                source: root.notifData ? root.notifData.imageUrl : ""
                width:  Math.min(parent.width  - 80, sourceSize.width  || parent.width)
                height: Math.min(parent.height - 80, sourceSize.height || parent.height)
                fillMode: Image.PreserveAspectFit
                smooth: true; asynchronous: false
            }
            Text {
                anchors { top: parent.top; right: parent.right; margins: 20 }
                text: "×"; font.pixelSize: 28; color: "white"; opacity: 0.7
                MouseArea { anchors.fill: parent; onClicked: imageViewer.visible = false }
            }
        }
    }

    Rectangle {
        id: card
        anchors { left: parent.left; right: parent.right; top: parent.top
                  leftMargin: 5; rightMargin: 5; topMargin: 4 }
        implicitHeight: Math.max(inner.implicitHeight + 26,
                                 thumbImg.visible ? 32 + thumbImg.height + 12 : 0)
        radius: 5
        clip:   true
        color: Qt.lighter(theme.background, 1.18)

        // Background click target — toggles expand/collapse. Declared first
        // (lowest z-order) so the accent bar, thumbnail, text, and buttons
        // all stack above it and keep first claim on clicks; this only
        // fires for clicks that land on empty card space none of those
        // claimed, which is exactly what we want (text stays selectable).
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: root.expandable ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: { if (root.expandable) root.expanded = !root.expanded }
        }

        // Urgency accent bar
        Rectangle {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: 3
            color: {
                if (!root.notifData) return theme.color1
                switch (root.notifData.urgency) {
                    case NotificationUrgency.Critical: return theme.color5
                    case NotificationUrgency.Low:      return theme.misc
                    default:                           return theme.color1
                }
            }
        }

        // Time + × in the card's top-right corner (always, image or not)
        Row {
            id: cornerRow
            z: 2                      // above the text column: nothing covers the ×
            anchors { right: parent.right; top: parent.top; rightMargin: 10; topMargin: 8 }
            spacing: 8
            Text {
                visible: root.copiedMsg !== ""
                text: root.copiedMsg
                font.family: theme.fontMain; font.pointSize: 7
                color: theme.color1
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: root.notifData ? _fmtTime(root.notifData.time) : ""
                font.family: theme.fontMain; font.pointSize: 7
                color: theme.color1; opacity: 0.65
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: dismissBtn; text: "×"; font.pixelSize: 17
                color: dismissMa.containsMouse
                       ? theme.color5
                       : Qt.rgba(theme.foreground.r,
                                 theme.foreground.g,
                                 theme.foreground.b, 0.30)
                anchors.verticalCenter: parent.verticalCenter
                Behavior on color { ColorAnimation { duration: 100 } }
                MouseArea {
                    id: dismissMa; anchors.fill: parent
                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: root.dismiss()
                }
            }
        }

        // ── Right-side thumbnail ──────────────────────────────────────────────
        Image {
            id: thumbImg
            visible: root.notifData && root.notifData.imageUrl !== ""
            source:  root.notifData ? root.notifData.imageUrl : ""
            // vertically centered, but never above y 32 (the time / × corner row)
            anchors { right: parent.right; rightMargin: 12 }
            y: Math.max(32, Math.round((card.height - height) / 2))
            width: 64; height: 64
            fillMode:     Image.PreserveAspectCrop
            smooth:       true
            asynchronous: false
            clip:         true
            layer.enabled: true
            layer.effect: null

            // Hover tint
            Rectangle {
                anchors.fill: parent
                color: thumbHover.containsMouse ? Qt.rgba(1,1,1,0.10) : "transparent"
                Behavior on color { ColorAnimation { duration: 100 } }
            }
            MouseArea {
                id: thumbHover; anchors.fill: parent
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: imageViewer.visible = true
            }
        }

        // ── Text content — shrinks right margin when thumbnail present ────────
        Column {
            id: inner
            anchors {
                left:        parent.left
                right:       thumbImg.visible ? thumbImg.left : parent.right
                top:         parent.top
                leftMargin:  14
                rightMargin: thumbImg.visible ? 10 : 12
                topMargin:   12
            }
            spacing: 4

            // Header: icon + app name (time and × are in the card corner, cornerRow)
            Item {
                width: parent.width; height: 18
                Row {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    spacing: 5
                    Image {
                        property bool isFilePath: {
                            var ic = root.notifData ? root.notifData.appIcon : ""
                            return ic.indexOf("file://") === 0 || ic.indexOf("/") === 0
                        }
                        visible: root.notifData && root.notifData.appIcon !== "" && !isFilePath
                        source: (root.notifData && !isFilePath && root.notifData.appIcon !== "")
                                ? ("image://icon/" + root.notifData.appIcon) : ""
                        width: 13; height: 13
                        anchors.verticalCenter: parent.verticalCenter; smooth: true
                    }
                    Text {
                        text: root.convo ? ("KDE Connect · " + root.convo.source)
                                         : (root.notifData ? (root.notifData.appName || "Notification") : "")
                        font.family: theme.fontMain; font.pointSize: 8
                        font.weight: Font.Medium; color: theme.color1
                        // stop before the corner's time / ×
                        elide: Text.ElideRight
                        width: Math.max(40, Math.min(implicitWidth, cornerRow.x - 8 - inner.x - x))
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            Item {
                width:   parent.width
                visible: root.notifData && (root.convo !== null || root.notifData.summary !== "")
                height:  Math.min(summaryEdit.contentHeight, summaryMetrics.lineSpacing * 2)
                clip:    true

                FontMetrics { id: summaryMetrics; font: summaryEdit.font }

                TextEdit {
                    id: summaryEdit
                    width: parent.width
                    text: root.convo ? root.convo.sender : (root.notifData ? root.notifData.summary : "")
                    font.family: theme.fontMain; font.pointSize: 9
                    font.weight: Font.Medium; color: theme.foreground
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    readOnly: true
                    selectByMouse: true
                    persistentSelection: true
                    cursorVisible: false
                    selectionColor: Qt.rgba(theme.color1.r,
                                             theme.color1.g,
                                             theme.color1.b, 0.35)

                    TapHandler { onTapped: summaryEdit.forceActiveFocus() }
                    onSelectedTextChanged: { selCopy.src = summaryEdit; selCopy.restart() }
                }
            }

            // Earlier messages in the same thread (oldest first, last 5)
            Column {
                width:   parent.width
                spacing: 2
                visible: root.notifData && root.notifData.history && root.notifData.history.length > 0
                Repeater {
                    model: (root.notifData && root.notifData.history) ? root.notifData.history.slice(-5) : []
                    Text {
                        required property var modelData
                        width: parent.width
                        text: root.convo ? notifState.convoText(modelData.body) : modelData.body
                        font.family: theme.fontMain; font.pointSize: 8
                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.40)
                        wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                    }
                }
            }

            Item {
                width:   parent.width
                visible: root.notifData && root.notifData.body !== ""
                height:  (root.expanded ? bodyEdit.contentHeight
                                         : Math.min(bodyEdit.contentHeight, bodyMetrics.lineSpacing * 4))
                         + (root.notifData && root.notifData.actions.length > 0 ? 2 : 0)
                clip:    true

                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                FontMetrics { id: bodyMetrics; font: bodyEdit.font }

                TextEdit {
                    id: bodyEdit
                    width: parent.width
                    text: root.convo ? root.convo.text : (root.notifData ? root.notifData.body : "")
                    font.family: theme.fontMain; font.pointSize: 8
                    color: Qt.rgba(theme.foreground.r,
                                   theme.foreground.g,
                                   theme.foreground.b, 0.68)
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    readOnly: true
                    selectByMouse: true
                    persistentSelection: true
                    cursorVisible: false
                    selectionColor: Qt.rgba(theme.color1.r,
                                             theme.color1.g,
                                             theme.color1.b, 0.35)

                    TapHandler { onTapped: bodyEdit.forceActiveFocus() }
                    onSelectedTextChanged: { selCopy.src = bodyEdit; selCopy.restart() }
                }
            }

            // "Copy code" for verification / 2FA messages and "Copy link" for messages with a
            // web link: always visible, one click
            Row {
              visible: root.code !== "" || root.link !== ""
              spacing: 6
              Rectangle {
                visible: root.code !== ""
                width: codeLbl.implicitWidth + 18; height: 22; radius: 2
                color: codeMa.containsMouse
                       ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.25)
                       : Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.10)
                border.width: 1
                border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.40)
                Behavior on color { ColorAnimation { duration: 100 } }
                Text {
                    id: codeLbl; anchors.centerIn: parent
                    text: root.copiedMsg === "Code copied \u2713" ? "Copied \u2713" : ("Copy code  " + root.code)
                    font.family: theme.fontMain; font.pointSize: 8; font.weight: Font.Medium
                    color: theme.color1
                }
                MouseArea {
                    id: codeMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.copyOut(root.code, "Code", true)
                }
              }
              Rectangle {
                visible: root.link !== ""
                width: linkLbl.implicitWidth + 18; height: 22; radius: 2
                color: linkMa.containsMouse
                       ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.25)
                       : Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.10)
                border.width: 1
                border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.40)
                Behavior on color { ColorAnimation { duration: 100 } }
                Text {
                    id: linkLbl; anchors.centerIn: parent
                    text: root.copiedMsg === "Link copied ✓" ? "Copied ✓" : "Copy link"
                    font.family: theme.fontMain; font.pointSize: 8; font.weight: Font.Medium
                    color: theme.color1
                }
                MouseArea {
                    id: linkMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.copyOut(root.link, "Link")
                }
              }
            }

            Text {
                visible: root.expandable
                text: root.expanded ? "▴ Show less" : "▾ Show more"
                font.family: theme.fontMain; font.pointSize: 7
                color: theme.color1; opacity: 0.75
                topPadding: 1
            }

            Row {
                visible: (root.expanded || root.urgent) && root.notifData && root.notifData.actions.length > 0
                spacing: 6; bottomPadding: 2
                Repeater {
                    model: root.notifData ? root.notifData.actions : null
                    Rectangle {
                        required property var modelData
                        // "inline-reply" is replaced by the reply box below when the app supports it
                        visible: modelData.identifier !== "default"
                                 && !(root.notifData.hasInlineReply && modelData.identifier === "inline-reply")
                        width: aLbl.implicitWidth + 18; height: 22; radius: 2
                        color: aMa.containsMouse
                               ? Qt.rgba(theme.color4.r,theme.color4.g,theme.color4.b,0.22)
                               : Qt.rgba(theme.color4.r,theme.color4.g,theme.color4.b,0.08)
                        border.color: Qt.rgba(theme.color4.r,theme.color4.g,theme.color4.b,0.30)
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: 100 } }
                        Text { id: aLbl; anchors.centerIn: parent; text: modelData.text
                               font.family: theme.fontMain; font.pointSize: 7
                               color: theme.color4 }
                        MouseArea {
                            id: aMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: notifState.invokeAction(root.notifData.id, modelData.identifier)
                        }
                    }
                }
            }

            // ── Inline reply (KDE Connect texts, chat apps) ─────────────────
            Rectangle {
                id: replyBox
                visible: root.expanded && root.notifData && root.notifData.hasInlineReply
                width: parent.width; height: 26; radius: 2
                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05)
                border.width: 1
                border.color: replyInput.activeFocus
                              ? theme.color1
                              : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.15)


                function send() {
                    var t = replyInput.text.trim()
                    if (t === "") return
                    var ok = notifState.reply(root.notifData.id, t)
                    if (ok) { replyInput.text = ""; replyInput.focus = false; PanelKeyboard.typing = false }   // keep the text if it didn't go out
                    sentLbl.failed = !ok
                    sentLbl.visible = true; sentTimer.restart()
                }

                TextInput {
                    id: replyInput
                    // The center only takes the keyboard while PanelKeyboard.typing is set, and on
                    // Wayland this field can't get focus before its window has the keyboard. So the
                    // click (MouseArea below) sets typing first; it's cleared on send, Esc, or
                    // when the center closes, not on a transient focus loss.
                    onActiveFocusChanged: if (activeFocus) PanelKeyboard.typing = true
                    anchors { fill: parent; leftMargin: 8; rightMargin: 28 }
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    font.family: theme.fontMain; font.pointSize: 8
                    color: sentLbl.visible ? "transparent" : theme.foreground   // status text shows on top briefly
                    selectByMouse: true
                    selectionColor: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.35)
                    onAccepted: replyBox.send()
                    Keys.onEscapePressed: { text = ""; focus = false; PanelKeyboard.typing = false }

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: replyInput.text === "" && !sentLbl.visible
                        text: (root.notifData && root.notifData.inlineReplyPlaceholder) || "Reply…"
                        font: replyInput.font
                        color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.35)
                    }
                    Text {
                        id: sentLbl
                        property bool failed: false
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: false
                        text: failed ? "Couldn\u2019t send \u2014 reply on the phone" : "Sent \u2713"
                        font: replyInput.font
                        color: failed ? theme.color3 : theme.color1
                    }
                    Timer { id: sentTimer; interval: 2500; onTriggered: sentLbl.visible = false }
                }

                // On top of the field until typing starts. The field can't take focus while the
                // center's window has no keyboard (Wayland), and it swallowed the click silently, so
                // the keyboard was never requested. This click requests it, then focuses the field;
                // after that it steps aside so clicks reach the field (cursor placement, selection).
                MouseArea {
                    anchors { fill: parent; rightMargin: 26 }
                    enabled: !replyInput.activeFocus
                    cursorShape: Qt.IBeamCursor
                    onPressed: {
                        PanelKeyboard.typing = true
                        focusRetry.tries = 0; focusRetry.start()
                    }
                }
                // keyboard focus arrives a moment after the request; retry focusing until it has
                Timer {
                    id: focusRetry
                    property int tries: 0
                    interval: 30; repeat: true
                    onTriggered: {
                        replyInput.forceActiveFocus()
                        if (replyInput.activeFocus || ++tries > 20) stop()
                    }
                }

                Text {
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: "\uF1D8"   // paper plane
                    font.family: theme.fontMono; font.pixelSize: 13
                    color: sendMa.containsMouse ? theme.color1
                                                : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.45)
                    MouseArea { id: sendMa; anchors.fill: parent; anchors.margins: -4
                                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: replyBox.send() }
                }
            }
        }
    }

    function _fmtTime(t) {
        if (!t) return ""
        var s = Math.floor((new Date() - t) / 1000)
        if (s < 60)    return "Now"
        if (s < 3600)  return Math.floor(s / 60)   + "m ago"
        if (s < 86400) return Math.floor(s / 3600)  + "h ago"
        return Math.floor(s / 86400) + "d ago"
    }
}
