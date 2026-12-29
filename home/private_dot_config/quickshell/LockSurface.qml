import QtQuick
import QtQuick.Effects

// What each screen shows while locked (layout ported from hyprlock.conf):
// overview backdrop (or wallpaper), date, big clock, square white input (hyprlock rounding = -2).
Item {
    id: root
    required property var ctx
    property bool preview: false
    // on-screen keyboard (LockKeys.qml, same keys as the normal one): opens on the first touch, or with the ⌨ button; the password
    // box moves up above it and the clock fades out to make room
    property bool oskShown: preview     // the preview shows it open
    // a touch-mode screen (phone / tablet stream, touchscreen) locks with the keyboard already open:
    // a first tap on a lock screen isn't always caught, and with no keyboard there's no other way in
    property string screenName: ""
    function openIfTouch() { if (!preview && ctx.locked && theme.isTouch(screenName)) oskShown = true }
    Component.onCompleted: openIfTouch()
    onScreenNameChanged: openIfTouch()
    Connections { target: root.ctx; function onLockedChanged() { root.openIfTouch() } }
    // controller: Y opens the keyboard on the focused screen; while open it gets every button
    readonly property bool padHere: screenName === ctx.padScreen
    Binding { target: root.ctx; property: "padKeys"; value: root.oskShown; when: root.padHere }
    Connections {
        target: root.ctx
        function onPadNav(dir) { if (root.padHere && root.oskShown) osk.padNav(dir) }
        function onPadButton(b) {
            if (!root.padHere) return
            if (root.oskShown) osk.padButton(b)
            else if (b === "y") { root.oskShown = true; osk.padOpened() }
        }
    }
    readonly property real lift: oskShown ? Math.max(0, height / 2 + 230 + 50 - (height - osk.height - 24)) : 0

    // lock image (Lock.qml: overview backdrop, else wallpaper), undimmed
    Image {
        anchors.fill: parent
        source: root.ctx.wallpaper !== "" ? "file://" + root.ctx.wallpaper : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
    }

    // clock
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.now = new Date() }
    function _time(d) {
        var h = d.getHours() % 12; if (h === 0) h = 12
        var m = d.getMinutes()
        return h + ":" + (m < 10 ? "0" : "") + m
    }

    Text {
        layer.enabled: true   // soft dark halo instead of Text.Outline (that one looked blocky)
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                       shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        id: dateText
        opacity: root.oskShown ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 150 } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: timeText.top
        anchors.bottomMargin: 10
        text: Qt.formatDate(root.now, "dddd, MMMM dd")
        color: "#f2f3f4"
        font.family: theme.fontMain
        font.pixelSize: 30
    }
    Text {
        layer.enabled: true   // soft dark halo instead of Text.Outline (that one looked blocky)
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                       shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        id: timeText
        opacity: root.oskShown ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 150 } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -200
        text: root._time(root.now)
        color: "#f2f3f4"
        font.family: theme.fontMain
        font.pixelSize: 128
    }

    // fingerprint match: dots fill the box left to right, then Lock.qml unlocks
    property int fpDots: 0
    NumberAnimation on fpDots { id: fpFill; running: false; from: 0; to: 9; duration: 750 }
    Connections {
        target: root.ctx
        function onStateChanged() { if (root.ctx.state === "fp") fpFill.restart() }
    }

    // input box (square like hyprlock, dots centered)
    Rectangle {
        id: field
        width: 250; height: 60
        radius: 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: 200 - root.lift
        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        color: "white"
        border.width: 2
        border.color: root.ctx.state === "checking" ? "#cc8822"
                    : root.ctx.state === "fail"     ? "#cc2222"
                    : "white"
        Behavior on border.color { ColorAnimation { duration: 150 } }
        clip: true                       // nothing (dots, fail text) ever draws outside the box
        // dots that fit inside the border with 12 px padding each side (12 at 250 px); longer
        // passwords keep showing a full row
        readonly property int maxDots: Math.max(1, Math.floor((width - 2 * border.width - 24 + 6) / (12 + 6)))

        Row {
            anchors.centerIn: parent
            spacing: 6
            visible: root.ctx.state !== "fail"
            Repeater {
                model: Math.min(root.ctx.state === "fp" ? root.fpDots : root.ctx.buffer.length, field.maxDots)
                Rectangle { width: 12; height: 12; radius: 6; color: theme.background; anchors.verticalCenter: parent.verticalCenter }
            }
        }
        Text {
            anchors.centerIn: parent
            width: field.width - 24
            height: field.height - 8
            visible: root.ctx.state === "fail"
            text: root.ctx.failText
            color: "#cc2222"
            font.family: theme.fontMain
            font.pixelSize: 16
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap              // a long fail text wraps, then shrinks to fit the box
            fontSizeMode: Text.Fit
            minimumPixelSize: 9
        }

    // little shake on failure
        SequentialAnimation on anchors.horizontalCenterOffset {
            id: shake
            running: false
            NumberAnimation { to: -12; duration: 40 }
            NumberAnimation { to:  12; duration: 60 }
            NumberAnimation { to:  -8; duration: 60 }
            NumberAnimation { to:   0; duration: 40 }
        }
        Connections {
            target: root.ctx
            function onStateChanged() { if (root.ctx.state === "fail") shake.restart() }
        }
    }

    // fingerprint / PAM messages
    Text {
        layer.enabled: true   // soft dark halo instead of Text.Outline (that one looked blocky)
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                       shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: field.bottom
        anchors.topMargin: 16
        text: root.ctx.message
        width: Math.min(implicitWidth, parent.width - 40); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
        visible: text !== ""
        color: "#f2f3f4"
        font.family: theme.fontMain
        font.pixelSize: 16
    }

    Text {
        layer.enabled: true   // soft dark halo instead of Text.Outline (that one looked blocky)
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                       shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        visible: root.preview
        anchors { top: parent.top; right: parent.right; margins: 20 }
        text: "lock preview"
        color: "#f2f3f4"; opacity: 0.6
        font.family: theme.fontMain; font.pixelSize: 14
    }

    // keyboard: typed text goes into the shared buffer
    Item {
        anchors.fill: parent
        focus: !root.preview
        Component.onCompleted: if (!root.preview) forceActiveFocus()
        Keys.onPressed: function(e) {
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.ctx.submit()
            else if (e.key === Qt.Key_Escape) root.ctx.buffer = ""
            else if (e.key === Qt.Key_Backspace) {
                if (e.modifiers & Qt.ControlModifier) root.ctx.buffer = ""
                else root.ctx.buffer = root.ctx.buffer.slice(0, -1)
            }
            else if (e.text !== "" && e.text.charCodeAt(0) >= 32
                     && !(e.modifiers & Qt.ControlModifier) && root.ctx.state !== "checking") {
                if (root.ctx.state === "fail") root.ctx.state = ""
                root.ctx.buffer += e.text
            }
            e.accepted = true
        }
    }
    MouseArea {
        anchors.fill: parent; cursorShape: Qt.ArrowCursor
        // a finger or pen on the screen opens the keyboard (mouse clicks don't: use ⌨). Inside the
        // MouseArea so it sees the touch before the MouseArea takes it.
        TapHandler {
            acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus
            enabled: !root.preview
            onTapped: root.oskShown = true
        }
    }

    // ⌨ toggle under the password box
    Rectangle {
        anchors.horizontalCenter: field.horizontalCenter
        anchors.top: field.bottom
        anchors.topMargin: root.ctx.message !== "" ? 50 : 16
        width: 56; height: 40; radius: 5
        color: kbTap.pressed ? Qt.rgba(1, 1, 1, 0.35) : Qt.rgba(0, 0, 0, 0.35)
        Text { anchors.centerIn: parent; text: "⌨"; color: "#f2f3f4"; font.pixelSize: 22 }
        MouseArea { id: kbTap; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.oskShown = !root.oskShown }

        // controller connected: its Y button drawn under ⌨ (Xbox yellow Y, PlayStation green △)
        Rectangle {
            visible: root.ctx.pads > 0 && !root.oskShown
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.bottom; topMargin: 10 }
            width: 34; height: 34; radius: 17
            readonly property color tint: root.ctx.padY === "△" ? "#40c4a8" : "#f2c230"
            color: Qt.rgba(0, 0, 0, 0.45)
            border.width: 2; border.color: tint
            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: root.ctx.padY === "△" ? -1 : 0
                text: root.ctx.padY; color: parent.tint
                font.family: "JetBrainsMono Nerd Font"; font.bold: true; font.pixelSize: root.ctx.padY === "△" ? 21 : 18
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.oskShown = true }
        }
    }

    LockKeys {
        id: osk
        ctx: root.ctx
        preview: root.preview
        visible: root.oskShown
        screenW: root.width
        screenH: root.height
        onHideRequested: root.oskShown = false
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
    }
}
