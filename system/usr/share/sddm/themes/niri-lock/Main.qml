import QtQuick
import QtQuick.Effects
import SddmComponents 2.0

// SDDM login screen laid out like the quickshell lock screen (LockSurface.qml):
// wallpaper, date, big clock, square white password box with dots, shake + red border
// on a wrong password. Logs in the last user (else the first one). Bottom left: the desktop to
// start, the last used one at first; click it (or Tab) for the list. Hidden when only one is installed.
Rectangle {
    id: root
    width: 1920; height: 1080
    color: "black"

    readonly property color textColor: config.textColor || "#f2f3f4"
    readonly property color dotColor:  config.dotColor  || "#282828"
    readonly property string fontName: config.font || "Monocraft"
    property string state_: ""            // "" | "checking" | "fail"

    // ── who / which session ─────────────────────────────────────────────────
    property string firstUser: ""
    property int    niriIndex: -1
    readonly property string user: userModel.lastUser !== "" ? userModel.lastUser : firstUser
    // picked below, else the last-used one, else niri
    property int    picked: -1
    readonly property int session: picked >= 0 ? picked
                                   : sessionModel.lastIndex >= 0 && sessionModel.lastIndex < sessions.count ? sessionModel.lastIndex
                                   : Math.max(0, niriIndex)
    property var  sessionNames: ({})
    property bool menuOpen: false
    property int  hot: 0                  // highlighted row while the list is open
    function openMenu() { hot = session; menuOpen = true; pw.forceActiveFocus() }
    function pick(i)    { picked = i; menuOpen = false; pw.forceActiveFocus() }
    function step(d)    { hot = (hot + d + sessions.count) % sessions.count }
    Repeater { model: userModel; Item { Component.onCompleted: if (index === 0) root.firstUser = model.name } }
    Repeater { model: sessionModel; Item { Component.onCompleted: if (root.niriIndex < 0 && /niri/i.test(model.name)) root.niriIndex = index } }

    function submit() {
        if (state_ === "checking" || pw.text === "") return
        state_ = "checking"
        sddm.login(root.user, pw.text, root.session)
    }
    Connections {
        target: sddm
        function onLoginFailed() { pw.text = ""; root.state_ = "fail"; shake.restart(); failReset.restart() }
    }
    Timer { id: failReset; interval: 2500; onTriggered: if (root.state_ === "fail") root.state_ = "" }

    // ── background (undimmed, like the lock screen) ─────────────────────────
    Image {
        anchors.fill: parent
        source: config.background ? Qt.resolvedUrl(config.background) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }

    // ── clock ───────────────────────────────────────────────────────────────
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.now = new Date() }
    function time(d) {
        var h = d.getHours() % 12; if (h === 0) h = 12
        var m = d.getMinutes()
        return h + ":" + (m < 10 ? "0" : "") + m
    }
    Text {
        layer.enabled: true   // soft dark halo instead of Text.Outline (that one looked blocky)
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                       shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        anchors { horizontalCenter: parent.horizontalCenter; bottom: timeText.top; bottomMargin: 10 }
        text: Qt.formatDate(root.now, "dddd, MMMM dd")
        color: root.textColor; font.family: root.fontName; font.pixelSize: 30
    }
    Text {
        layer.enabled: true   // soft dark halo instead of Text.Outline (that one looked blocky)
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                       shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        id: timeText
        anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: -200 }
        text: root.time(root.now)
        color: root.textColor; font.family: root.fontName; font.pixelSize: 128
    }

    // ── password box ────────────────────────────────────────────────────────
    Rectangle {
        id: field
        width: 250; height: 60
        anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: 200 }
        color: "white"
        border.width: 2
        border.color: root.state_ === "fail" ? "#cc2222" : "white"   // white while checking: only a wrong password shows color
        Behavior on border.color { ColorAnimation { duration: 150 } }

        // the real input is invisible; the box only shows dots
        TextInput {
            id: pw
            anchors.fill: parent
            opacity: 0
            focus: true
            echoMode: TextInput.Password
            onTextChanged: if (text !== "" && root.state_ === "fail") root.state_ = ""
            Keys.onReturnPressed: root.menuOpen ? root.pick(root.hot) : root.submit()
            Keys.onEnterPressed:  root.menuOpen ? root.pick(root.hot) : root.submit()
            Keys.onEscapePressed: if (root.menuOpen) root.menuOpen = false; else text = ""
            Keys.onTabPressed:    if (root.menuOpen) root.step(1); else if (sessions.count > 1) root.openMenu()
            Keys.onUpPressed:     if (root.menuOpen) root.step(-1)
            Keys.onDownPressed:   if (root.menuOpen) root.step(1)
        }
        Row {
            anchors.centerIn: parent
            spacing: 6
            visible: root.state_ !== "fail"
            Repeater {
                model: Math.min(pw.text.length, 12)
                Rectangle { width: 12; height: 12; radius: 6; color: root.dotColor; anchors.verticalCenter: parent.verticalCenter }
            }
        }
        Text {
            anchors.centerIn: parent
            visible: root.state_ === "fail"
            text: config.failText || "wrong password"
            color: "#cc2222"; font.family: root.fontName; font.pixelSize: 16
        }
        SequentialAnimation on anchors.horizontalCenterOffset {
            id: shake; running: false
            NumberAnimation { to: -12; duration: 40 }
            NumberAnimation { to:  12; duration: 60 }
            NumberAnimation { to:  -8; duration: 60 }
            NumberAnimation { to:   0; duration: 40 }
        }
        MouseArea { anchors.fill: parent; onClicked: pw.forceActiveFocus() }
    }

    Text {
        layer.enabled: true   // soft dark halo instead of Text.Outline (that one looked blocky)
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                       shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        anchors { horizontalCenter: parent.horizontalCenter; top: field.bottom; topMargin: 16 }
        visible: keyboard.capsLock
        text: "Caps Lock is on"
        color: root.textColor; font.family: root.fontName; font.pixelSize: 16
    }

    // ── desktop to start, bottom left: the current one, click for the list ──
    MouseArea { anchors.fill: parent; enabled: root.menuOpen; onClicked: root.menuOpen = false }   // click elsewhere: close
    Text {
        id: sessionLabel
        layer.enabled: true
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                    shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        anchors { left: parent.left; bottom: parent.bottom; margins: 24 }
        visible: sessions.count > 1
        text: (root.sessionNames[root.session] || "") + (root.menuOpen ? " \u25BC" : " \u25B2")
        color: root.textColor
        opacity: root.menuOpen || labelHov.hovered ? 1 : 0.5
        font.family: root.fontName; font.pixelSize: 16
        HoverHandler { id: labelHov }
        MouseArea { anchors.fill: parent; anchors.margins: -10; onClicked: root.menuOpen ? root.menuOpen = false : root.openMenu() }
    }
    Rectangle {
        anchors { left: sessionLabel.left; bottom: sessionLabel.top; bottomMargin: 12 }
        visible: root.menuOpen
        color: root.dotColor
        width: Math.max(180, sessionCol.implicitWidth)
        height: Math.min(sessionCol.implicitHeight, root.height * 0.6)
        clip: true
        Flickable {                        // scrolls when there are very many
            id: flick
            anchors.fill: parent
            contentHeight: sessionCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: sessionCol
                Repeater {
                    id: sessions
                    model: sessionModel
                    Rectangle {
                        readonly property string label: model.name.toLowerCase()
                        readonly property bool   lit: index === root.hot
                        implicitWidth: rowText.implicitWidth + 32
                        width: Math.max(180, sessionCol.implicitWidth); height: 36
                        color: lit ? "white" : "transparent"
                        onLitChanged: if (lit && root.menuOpen) flick.contentY = Math.max(Math.min(flick.contentY, y), y + height - flick.height)
                        Component.onCompleted: { var n = Object.assign({}, root.sessionNames); n[index] = label; root.sessionNames = n }
                        Text {
                            id: rowText
                            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                            text: parent.label
                            color: parent.lit ? root.dotColor : "white"
                            font.family: root.fontName; font.pixelSize: 16
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: root.hot = index
                            onClicked: root.pick(index)
                        }
                    }
                }
            }
        }
    }

    // ── power, bottom right (quiet until hovered) ───────────────────────────
    Row {
        anchors { right: parent.right; bottom: parent.bottom; margins: 24 }
        spacing: 24
        Repeater {
            model: [ { label: "reboot",    ok: sddm.canReboot,   act: function() { sddm.reboot() } },
                     { label: "power off", ok: sddm.canPowerOff, act: function() { sddm.powerOff() } } ]
            Text {
                layer.enabled: true   // soft dark halo instead of Text.Outline (that one looked blocky)
                    layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.85
                                               shadowBlur: 0.35; blurMax: 10; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
                visible: modelData.ok
                text: modelData.label
                color: root.textColor
                opacity: hov.hovered ? 1 : 0.5
                font.family: root.fontName; font.pixelSize: 16
                HoverHandler { id: hov }
                MouseArea { anchors.fill: parent; onClicked: modelData.act() }
            }
        }
    }

    Component.onCompleted: pw.forceActiveFocus()
}
