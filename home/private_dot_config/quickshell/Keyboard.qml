import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick.Effects

// On-screen keyboard. Types through ~/scripts/input/inputd.py (a uinput virtual keyboard, so niri
// binds like Super+1 work). Never takes keyboard focus: the focused window keeps it.
//   qs ipc call osk toggle | open | close
// Ctrl / Alt / Super / Shift are sticky: tap = next key only, tap again = locked, again = off.
// Hold a key for the small value in its corner (q-p = 1-0, [ = -, ] = =, Esc = Tab; F-keys on the 123 page).
// The bottom-left key switches letters <-> 123 (numbers, F-keys, Home/End/PgUp/PgDn, Ins/Del, PrtSc, \).
// ◐ = see-through, the size key (right of /) = small / large / full width. OSK_RESERVE (touch-mode.sh options): off (default) = float over windows, on = push them up.
Scope {
    id: root
    property bool shown: false
    property string error: ""
    // the ◐ key cycles solid -> dim -> see-through; holding it hides the keyboard until released (peek)
    property int clarity: 0
    readonly property bool dim: clarity === 1
    readonly property bool seeThrough: clarity === 2
    property bool peek: false
    property var peekKey: null
    Timer { id: peekTimer; interval: 350; onTriggered: { root.peek = true; if (root.peekKey) root.peekKey.repeated = true } }
    // controller: Super held with LB (padd.py) lights the Super key; right stick click = ◐ (tap cycles,
    // hold hides the keyboard until released)
    property bool padSuper: false
    Timer { id: rsPeek; interval: 350; onTriggered: root.peek = true }
    // OSK_RESERVE=on in ~/.config/touch-mode/config: push windows up; default (off): float over them
    // OSK_RESERVE_PORTRAIT=on|off overrides it on a portrait screen (same/absent = follow OSK_RESERVE)
    readonly property bool reserve: {
        const t = conf.text(), p = t.match(/^OSK_RESERVE_PORTRAIT=(on|off)\s*$/m)
        return portrait && p ? p[1] === "on" : /^OSK_RESERVE=on\s*$/m.test(t)
    }
    // OSK_SIZE: small (60% of the screen, up to 1200 px), large (80%, up to 1600), full (edge to edge); the size key cycles it
    readonly property string configSize: { const m = conf.text().match(/^OSK_SIZE=(small|large|full)\s*$/m); return m ? m[1] : "small" }
    // sizeOverride: a size for this time only (shell.qml: a panel text field opens it small). The size key
    // then cycles the override and leaves OSK_SIZE alone; it's cleared when the keyboard closes.
    property string sizeOverride: ""
    // a panel text field is using the keyboard (shell.qml): the size key flips Small <-> Full only;
    // Large neither fits beside the panel nor covers the screen, and looked odd next to it
    property bool forPanel: false
    // portrait screen (phone streaming in portrait): always full width; small/large would be tiny there
    readonly property bool portrait: !!targetScreen && targetScreen.height > targetScreen.width
    readonly property string size: portrait ? "full" : sizeOverride !== "" ? sizeOverride : configSize
    function nextSize() {
        const n = forPanel ? (size === "small" ? "full" : "small")
                           : { small: "large", large: "full", full: "small" }[size]
        if (sizeOverride !== "") { sizeOverride = n; return }
        Quickshell.execDetached(["sh", "-c", "\"$HOME/scripts/touch-mode.sh\" set OSK_SIZE " + n])
    }
    FileView {
        id: conf
        path: Quickshell.env("HOME") + "/.config/touch-mode/config"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    // the helper starts on first use and then stays (no startup delay on later shows)
    onShownChanged: {
        if (!shown && !raising) { sizeOverride = ""; forPanel = false }   // a one-time size ends with the keyboard
        // niri-style diagonal wipe in / out (Wipe.qml)
        if (raising) kwipe.snap(shown)
        else if (shown) kwipe.open()
        else kwipe.close()
        if (shown && !helper.running) helper.running = true
        // the controller highlight is remembered while hidden (size switches re-map the keyboard too)
        // and comes back when a controller opens it again
        if (!shown) { if (selRow >= 0) { lastRow = selRow; lastCol = selCol } selRow = -1; selCol = -1 }
        if (!shown && !raising) board.page = 0   // phone layout: back to letters next time
        else if (byPad && !raising && lastRow >= 0) { selRow = lastRow; selCol = lastCol }
    }

    // modifier state: 0 off, 1 next key only, 2 locked
    property var mods: ({ shift: 0, ctrl: 0, alt: 0, meta: 0 })
    function modState(m) { return mods[m] || 0 }
    function setMod(m, v) { const n = Object.assign({}, mods); n[m] = v; mods = n }
    // controller RB: held = Shift down for every key typed meanwhile, off on release; a quick tap
    // (no key typed) = the usual cycle (next key only -> locked -> off)
    property bool rbHeld: false
    property bool rbUsed: false
    property int rbPrev: 0
    property real rbAt: 0
    function cycleMod(m) {
        const n = Object.assign({}, mods); n[m] = (n[m] + 1) % 3; mods = n
    }
    function releaseOneShots() {
        const n = Object.assign({}, mods)
        for (const k in n) if (n[k] === 1) n[k] = 0
        mods = n
    }
    readonly property bool shifted: modState("shift") > 0

    // the screen: touch mode's screen if on, else (or when opened with a controller) the focused one
    property bool byPad: false
    // put the keyboard back on top of overlays that opened after it (rofi from the sheet's Apps):
    // layer surfaces of one layer stack in the order they were mapped
    // (no animation for that: it must be a real unmap + map)
    property bool raising: false
    // true while the keyboard is on screen, including its close wipe (the bar waits for it)
    readonly property bool onScreen: kwipe.shown
    function raise() {
        if (!shown) { shown = true; return }
        const r = selRow, c = selCol       // a re-map keeps the highlight as it was
        raising = true; shown = false
        Qt.callLater(() => { shown = true; selRow = r; selCol = c; raising = false })
    }
    readonly property var targetScreen: {
        // the focused screen if touch mode is on there (or opened by controller), else touch mode's first
        let focused = ""
        const ws = niriIpc.workspaces || []
        for (let i = 0; i < ws.length; i++) if (ws[i].is_focused) { focused = ws[i].output; break }
        const name = byPad ? focused : theme.touchPick(focused)
        for (let i = 0; i < Quickshell.screens.length; i++)
            if (Quickshell.screens[i].name === name) return Quickshell.screens[i]
        return Quickshell.screens[0]
    }

    // tell panels where the keyboard is (PanelKeyboard.inOsk)
    Binding { target: PanelKeyboard; property: "oskScreen"; value: root.shown && root.targetScreen ? root.targetScreen.name : "" }
    Binding {
        target: PanelKeyboard; property: "oskTop"
        value: root.targetScreen ? root.targetScreen.height - win.implicitHeight
               - (win.exclusionMode === ExclusionMode.Ignore ? 0 : theme.barHeightFor(root.targetScreen)) : 1e9
    }
    Binding { target: PanelKeyboard; property: "oskLeft"; value: win.margins.left }
    Binding { target: PanelKeyboard; property: "oskRight"; value: win.margins.left + win.implicitWidth }
    Binding { target: PanelKeyboard; property: "oskBeside"; value: win.beside }

    IpcHandler {
        target: "osk"
        function toggle(): void { root.byPad = false; root.shown = !root.shown }
        function open(): void { root.byPad = false; root.shown = true }
        function close(): void { root.shown = false }
        function isShown(): bool { return root.shown }
        function seeThrough(): void { root.clarity = (root.clarity + 1) % 3 }
        // put it back on top of overlays opened after it (wallpaper picker, rofi); nothing if hidden
        function raise(): void { if (root.shown) root.raise() }
        // type one key and light it up, e.g. tap KEY_F or tap meta:KEY_SPACE (scripts/rofi/Rice Script); only while
        // the keyboard is up
        function tap(code: string): bool { return root.tap(code) }
    }
    function tap(code) {
        if (!shown || !helper.running) return false
        const held = code.split(":"); code = held.pop()
        for (let r = 0; r < rows.length; r++)
            for (let c = 0; c < rows[r].length; c++)
                if (rows[r][c][2] === code) {
                    selRow = r; selCol = c
                    for (const m of held) setMod(m, 1)      // one-shot: send() lets go of it again
                    send(code); return true
                }
        return false
    }

    Process {
        id: helper
        command: ["python3", Quickshell.env("HOME") + "/scripts/input/inputd.py"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: function(line) {
                if (line.startsWith("error")) { root.error = line.slice(6); console.warn("osk:", line) }
                else if (line === "ready") root.error = ""
                else if (line === "esc" && root.shown) root.shown = false   // Esc on a real keyboard
            }
        }
    }

    // ---- controller (Controller.qml): highlight a key with the D-pad / stick
    // A type · B backspace · X space · Y close · LB Super (held) · RB Shift (hold / tap) · LT/RT ← → (repeat) · R-stick click ◐ (hold: hide) · Start Enter · Select Esc
    property int selRow: -1
    property int selCol: -1
    property int lastRow: -1
    property int lastCol: -1
    function padNav(dir) {
        if (selRow < 0) { selRow = lastRow >= 0 ? lastRow : 2; selCol = lastRow >= 0 ? lastCol : 1; return }
        const to = board.step(selRow, selCol, dir)
        selRow = to[0]; selCol = to[1]
    }
    function padButton(b) {
        if (b === "a") {
            if (selRow < 0) { padNav(""); return }
            const k = rows[selRow][selCol]
            // a key with a hold value (top row → digits…): wait for the release, like touch
            if (k[5] && !padLong.running) { padLong.k = k; padLong.restart() }
            else if (!k[5]) press(k)
        }
        else if (b === "a_up") { if (padLong.running) { padLong.stop(); press(padLong.k) } }
        else if (b === "b") send("KEY_BACKSPACE")
        else if (b === "x") send("KEY_SPACE")
        else if (b === "y") shown = false
        // LB = Super is handled in padd.py (held, like a real key); RB = Shift (sticky, like tapping it)
        else if (b === "rb") { rbPrev = modState("shift"); rbHeld = true; rbUsed = false; rbAt = Date.now(); setMod("shift", 2) }
        else if (b === "rb_up") {
            rbHeld = false
            if (!rbUsed && Date.now() - rbAt < 350) setMod("shift", (rbPrev + 1) % 3)   // tap: cycle
            else setMod("shift", rbPrev === 2 ? 2 : 0)                                 // hold: back off
        }
        else if (b === "lt") send("KEY_LEFT")
        else if (b === "rt") send("KEY_RIGHT")
        else if (b === "rs") rsPeek.restart()
        else if (b === "rs_up") { if (root.peek) root.peek = false; else { rsPeek.stop(); root.clarity = (root.clarity + 1) % 3 } ; rsPeek.stop() }
        else if (b === "start") send("KEY_ENTER")
        else if (b === "select") send("KEY_ESC")
    }
    Timer {   // controller A held on a key with a hold value: type that instead (380 ms, as KeyGrid)
        id: padLong
        property var k: null
        interval: 380
        onTriggered: press([k[4], k[6] || k[4], k[5], 1])   // same as a touch hold (KeyGrid longT)
    }
    // a key was pressed (touch or controller A); returns true if it types (for hold-to-repeat)
    function press(k) {
        const c = k[2]
        if (c === "hide") { shown = false; return false }
        if (c === "seethrough") { clarity = (clarity + 1) % 3; return false }
        if (c === "size") { nextSize(); return false }
        if (c.startsWith("mod:")) { cycleMod(c.slice(4)); return false }
        if (c.startsWith("layer:")) { board.page = +c.slice(6); return false }   // page key (controller A)
        send(c)
        return true
    }

    function send(code) {
        if (!helper.running) return
        const m = []
        if (modState("ctrl"))  m.push("KEY_LEFTCTRL")
        if (modState("alt"))   m.push("KEY_LEFTALT")
        if (modState("meta"))  m.push("KEY_LEFTMETA")
        if (modState("shift") || code.startsWith("shift:")) m.push("KEY_LEFTSHIFT")
        if (code.startsWith("shift:")) code = code.slice(6)   // phone layout symbol: that key with Shift
        helper.write("key " + code + (m.length ? " " + m.join(" ") : "") + "\n")
        if (rbHeld) rbUsed = true
        releaseOneShots()
    }

    // the keys themselves (layout, look, touch) are in KeyGrid.qml, shared with the lock screen
    readonly property var rows: board.rows
    function kw(k) { return board.kw(k) }
    // ◐ held: KeyGrid calls these
    function peekStart(k) { peekKey = k; peekTimer.restart() }
    function peekEnd(k) { if (peekKey === k) { peekTimer.stop(); peek = false; peekKey = null } }

    PanelWindow {
        id: win
        screen: root.targetScreen
        visible: kwipe.shown && !(root.raising && !root.shown)
        Wipe { id: kwipe; w: win.width; h: win.height }
        contentItem.opacity: root.peek ? 0 : 1   // holding ◐: peek at what is underneath (input still works)
        contentItem.layer.enabled: kwipe.active
        contentItem.layer.effect: MultiEffect {
            maskEnabled: true; maskSource: kwipe.mask; maskThresholdMin: 0.5; maskSpreadAtMin: 0.02
        }
        anchors.bottom: true
        // Horizontal place: centred on the screen, or, while a right-side panel's text field is in use
        // (PanelKeyboard.avoidRight), centred in the space left of that panel when it fits there.
        anchors.left: true
        readonly property real _sw: root.targetScreen ? root.targetScreen.width : 1920
        readonly property real _avoid: root.targetScreen && PanelKeyboard.avoidScreen === root.targetScreen.name
                                       ? PanelKeyboard.avoidRight : 0
        readonly property bool beside: _avoid > 0 && _sw - _avoid - 16 >= implicitWidth
        margins.left: Math.max(0, Math.round(beside ? (_sw - _avoid - implicitWidth) / 2 : (_sw - implicitWidth) / 2))
        // full: edge to edge, flush with the bottom and covering the bar (which stays where it is
        // underneath), thinner frame; `fullReserve` below pushes windows up instead
        readonly property bool full: root.size === "full"
        // switching to/from full while open: map it again so the new layout (covering the bar, or
        // stacked above it) is placed from scratch; the bar could otherwise end up above the keyboard
        onFullChanged: if (root.shown) root.raise()
        implicitWidth: full ? board.screenW : board.width + 24
        implicitHeight: board.height + (full ? 10 : 22)
        // Overlay: above fullscreen windows, rofi (raised after it, see raise()) and skwd's picker
        WlrLayershell.layer:         WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace:     "quickshell-osk"
        // Ignore = flush over the bar (full); Auto = reserves its own height (windows move up);
        // Normal with no zone = stacks above the bar, covers windows. (No exclusiveZone binding: setting
        // it switches Quickshell back to Normal, which put the bar above the full keyboard at times.)
        // a fullscreen window on that screen hides the bar: sit on the screen edge then (stacking above the
        // bar's zone left a bar-high strip of the game showing under the keyboard)
        readonly property bool overFullscreen: {
            niriIpc.windowsRev
            const sc = root.targetScreen
            const w = sc ? niriIpc.activeWindowOn(sc.name) : null
            const sz = w && w.layout ? w.layout.window_size : null
            return !!sz && !w.is_floating && sz[0] >= sc.width && sz[1] >= sc.height
        }
        exclusionMode: full || overFullscreen ? ExclusionMode.Ignore : root.reserve ? ExclusionMode.Auto : ExclusionMode.Normal
        color: "transparent"

        // full + reserve: an empty strip stacked on the bar's own zone reserves the rest of the
        // keyboard's height, so windows still move up while the keyboard itself covers the bar
        PanelWindow {
            id: fullReserve
            screen: root.targetScreen
            visible: win.visible && win.full && root.reserve
            anchors { bottom: true; left: true; right: true }
            implicitHeight: 1
            exclusionMode: ExclusionMode.Normal
            exclusiveZone: Math.max(0, win.implicitHeight - theme.barHeightFor(root.targetScreen))
            mask: Region {}
            WlrLayershell.layer:         WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace:     "quickshell-osk-reserve"
            color: "transparent"
        }


        Rectangle {   // background with rounded top corners (bottom ones hidden below the edge)
            anchors.fill: parent
            anchors.bottomMargin: -radius
            radius: win.full ? 0 : 5         // full: square and flush with the screen edges
            color: Qt.rgba(theme.background.r, theme.background.g, theme.background.b, [0.97, 0.45, 0][root.clarity])
            border.width: win.full ? 0 : 1
            border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.3)
        }

        KeyGrid {
            id: board
            kb: root
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: win.full ? 5 : 12
            screenW: root.targetScreen ? root.targetScreen.width : 1920
            screenH: root.targetScreen ? root.targetScreen.height : 1080
        }
    }
}
