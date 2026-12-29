import QtQuick

// On-screen keyboard for the lock screen (LockSurface.qml): the same keys and look as the normal
// on-screen keyboard (KeyGrid.qml), but typing straight into the password (ctx.buffer). Nothing else
// can draw over a locked session, so it has to live inside the lock surface, and it doesn't go through
// inputd's virtual keyboard. Here: Enter unlocks, Esc clears, ▾ (hide) closes it; Shift and holding a key
// (digits) work as usual; Ctrl/Alt/Super, Tab, arrows and F-keys do nothing (nothing to do on a lock screen).
Rectangle {
    id: host
    required property var ctx
    property bool preview: false            // lock preview: keys work, Enter only clears
    property real screenW: 1920
    property real screenH: 1080
    signal hideRequested()

    // ---- what KeyGrid reads (see its header)
    // portrait screen (phone streaming in portrait): always full width = the phone layout, as Keyboard.qml
    property string chosenSize: "small"
    readonly property bool portrait: screenH > screenW
    readonly property string size: portrait ? "full" : chosenSize
    property int clarity: 0
    readonly property bool dim: clarity === 1
    readonly property bool seeThrough: clarity === 2
    property var mods: ({ shift: 0, ctrl: 0, alt: 0, meta: 0 })   // 0 off · 1 next key · 2 locked
    function modState(m) { return mods[m] || 0 }
    readonly property bool shifted: modState("shift") > 0
    readonly property bool padSuper: false
    property int selRow: -1                 // key highlighted by the controller
    property int selCol: -1
    readonly property string error: ""
    function peekStart(k) {}
    function peekEnd(k) {}

    // ---- controller (Controller.qml -> Lock.qml -> LockSurface.qml): same buttons as the normal keyboard
    // A type (hold: the small digit) · B backspace · X space · Y close · RB Shift (hold / tap) · Start Enter · Select clear
    function padOpened() { selRow = 1; selCol = 1 }
    function padNav(dir) {
        if (selRow < 0) { padOpened(); return }
        const to = grid.step(selRow, selCol, dir)
        selRow = to[0]; selCol = to[1]
    }
    function padButton(b) {
        if (b === "a") {
            if (selRow < 0) { padOpened(); return }
            const at = grid.step(selRow, selCol, ""), k = grid.rows[at[0]][at[1]]
            selRow = at[0]; selCol = at[1]
            if (k[5]) { padLong.k = k; padLong.restart() }      // has a hold value: decide on release
            else grid.press(k)
        }
        else if (b === "a_up") { if (padLong.running) { padLong.stop(); grid.press(padLong.k) } }
        else if (b === "b") send("KEY_BACKSPACE")
        else if (b === "x") send("KEY_SPACE")
        else if (b === "y") hideRequested()
        else if (b === "rb") { rbPrev = modState("shift"); rbUsed = false; rbAt = Date.now(); setMod("shift", 2) }
        else if (b === "rb_up") setMod("shift", !rbUsed && Date.now() - rbAt < 350 ? (rbPrev + 1) % 3 : rbPrev === 2 ? 2 : 0)
        else if (b === "rs") clarity = (clarity + 1) % 3
        else if (b === "start") press(["", "", "KEY_ENTER", 1])
        else if (b === "select") press(["", "", "KEY_ESC", 1])
    }
    property int rbPrev: 0
    property bool rbUsed: false
    property real rbAt: 0
    Timer {
        id: padLong
        property var k: null
        interval: 380
        onTriggered: grid.press([k[4], k[6] || k[4], k[5], 1])
    }
    onVisibleChanged: if (!visible) { padLong.stop(); selRow = -1; selCol = -1; mods = { shift: 0, ctrl: 0, alt: 0, meta: 0 } }

    function setMod(m, v) { const n = Object.assign({}, mods); n[m] = v; mods = n }
    function cycleMod(m) { const n = Object.assign({}, mods); n[m] = (n[m] + 1) % 3; mods = n }
    function releaseOneShots() {
        const n = Object.assign({}, mods)
        for (const k in n) if (n[k] === 1) n[k] = 0
        mods = n
    }
    function typeChar(ch) {
        if (ctx.state === "checking") return
        if (ctx.state === "fail") ctx.state = ""
        ctx.buffer += ch
        rbUsed = true
    }
    function press(k) {
        const c = k[2]
        if (c === "hide") { hideRequested(); return false }
        if (c === "seethrough") { clarity = (clarity + 1) % 3; return false }
        if (c === "size") { if (!portrait) chosenSize = ({ small: "large", large: "full", full: "small" })[chosenSize]; return false }
        if (c.startsWith("mod:")) { cycleMod(c.slice(4)); return false }
        if (c === "KEY_ENTER") { if (preview) ctx.buffer = ""; else ctx.submit(); releaseOneShots(); return false }
        if (c === "KEY_ESC") { ctx.buffer = ""; releaseOneShots(); return false }
        if (c === "KEY_BACKSPACE" || c === "KEY_SPACE") { send(c); return true }
        const ch = shifted ? k[1] : k[0]
        if (ch.length === 1 && !modState("ctrl") && !modState("alt") && !modState("meta")) typeChar(ch)
        releaseOneShots()
        return true
    }
    function send(code) {     // also hold-to-repeat
        if (code === "KEY_BACKSPACE") ctx.buffer = ctx.buffer.slice(0, -1)
        else if (code === "KEY_SPACE") typeChar(" ")
        releaseOneShots()
    }

    // same frame as the normal keyboard: rounded top corners, flush with the bottom edge
    readonly property bool full: size === "full"
    width: full ? screenW : grid.width + 24
    height: grid.height + (full ? 10 : 22)
    radius: full ? 0 : 5
    color: Qt.rgba(theme.background.r, theme.background.g, theme.background.b, [0.97, 0.45, 0][clarity])
    border.width: full ? 0 : 1
    border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.3)
    Rectangle {   // square off the bottom corners
        visible: !host.full
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: host.radius; color: host.color
    }

    KeyGrid {
        id: grid
        kb: host
        screenW: host.screenW
        screenH: host.screenH
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: host.full ? 5 : 12
    }
}
