import QtQuick

// KeyGrid: the key grid shared by the on-screen keyboard (Keyboard.qml: types through inputd) and the lock
// screen (LockKeys.qml: types into the password). Layout, look and touch handling live here; the
// host `kb` decides what a key does and holds the state. It provides:
//   size ("small" | "large" | "full")  clarity (0 solid, 1 dim, 2 see-through)  dim  seeThrough
//   shifted  padSuper  selRow  selCol  error  modState(m)
//   press(key) -> true if it typed · send(code) (hold-to-repeat) · peekStart(keyItem) · peekEnd(keyItem)
Item {
    id: board
    required property var kb
    property real screenW: 1920
    property real screenH: 1080
    readonly property bool full: kb.size === "full"
    // small / large scale with the screen (60% / 80% of its width, at most 1200 / 1600 px), so a small
    // screen (Surface: 1368x912 logical) gets a small keyboard too; full = edge to edge
    width: full ? screenW : Math.round(Math.min(screenW - 40, kb.size === "large" ? Math.min(1600, screenW * 0.8)
                                                                                   : Math.min(1200, screenW * 0.6)))
    height: col.height

    // Full size = a mobile layout: the wide outer keys get narrower (rows 14.5 units instead of 15)
    // and the keys taller, up to ~56% of the screen height
    readonly property var fullWidths: ({ KEY_ESC: 1.25, KEY_BACKSPACE: 1.25, KEY_TAB: 1.25, KEY_GRAVE: 1.25,
                                         "mod:shift": 1.5, "layer:0": 1.25, "layer:1": 1.25, KEY_SPACE: 6 })
    readonly property real rowUnits: phone ? 10 : full ? 14.5 : 15
    function kw(k) { return (full && !phone && fullWidths[k[2]] !== undefined) ? fullWidths[k[2]] : k[3] }

    // [label, shifted label, code, width units, hold label, hold code, shifted hold label]; code "mod:x" =
    // modifier, "layer:N" = page, "shift:KEY_X" = that key with Shift, "hide" / "seethrough" / "size" =
    // keyboard controls. Holding a key with a hold value ([4]/[5], shown small in its corner) types that instead.
    // Every row is 15 units wide so columns line up. Two pages, switched by the bottom-left key:
    //   0 letters: no number row; hold q-p = 1-0, [ = -, ] = =, Esc = Tab; Backspace top-right (holds to repeat)
    //   1 "123": number row (hold: F1-F12), Ins/Home/PgUp + Del/End/PgDn, PrtSc, \ and symbols;
    //     Space goes back to letters
    readonly property var digits: ["1","2","3","4","5","6","7","8","9","0"]
    readonly property var digitsShifted: ["!","@","#","$","%","^","&","*","(",")"]
    function hold(k, label, code, shiftedLabel) {
        const a = k.slice(0, 4); a[4] = label; a[5] = code; a[6] = shiftedLabel || label; return a
    }
    function sym(ch, code, w) { return [ch, ch, code, w || 1] }
    readonly property var deskShiftRow: [["Shift","Shift","mod:shift",2], ["z","Z","KEY_Z",1], ["x","X","KEY_X",1],
        ["c","C","KEY_C",1], ["v","V","KEY_V",1], ["b","B","KEY_B",1], ["n","N","KEY_N",1], ["m","M","KEY_M",1],
        [",","<","KEY_COMMA",1], [".",">","KEY_DOT",1], ["/","?","KEY_SLASH",1], ["size","size","size",1],
        ["","","KEY_UP",1], ["","","seethrough",1]]
    function deskBottom(pg) {
        return [pg === 0 ? sym("123","layer:1",1.5) : sym("ABC","layer:0",1.5),
                ["Ctrl","Ctrl","mod:ctrl",1], ["Super","Super","mod:meta",1.25], ["Alt","Alt","mod:alt",1],
                ["","","KEY_SPACE",6.25], ["","","hide",1], ["","","KEY_LEFT",1],
                ["","","KEY_DOWN",1], ["","","KEY_RIGHT",1]]
    }
    readonly property var deskLetters: [
        [hold(["Esc","Esc","KEY_ESC",1.5], "Tab", "KEY_TAB")].concat(
            ["q","w","e","r","t","y","u","i","o","p"].map((c, i) =>
                hold([c, c.toUpperCase(), "KEY_" + c.toUpperCase(), 1], digits[i], "KEY_" + digits[i], digitsShifted[i])),
            [hold(["[","{","KEY_LEFTBRACE",1], "-", "KEY_MINUS", "_"), hold(["]","}","KEY_RIGHTBRACE",1], "=", "KEY_EQUAL", "+"),
             ["⌫","⌫","KEY_BACKSPACE",1.5]]),
        [["`","~","KEY_GRAVE",1.75], ["a","A","KEY_A",1], ["s","S","KEY_S",1], ["d","D","KEY_D",1],
         ["f","F","KEY_F",1], ["g","G","KEY_G",1], ["h","H","KEY_H",1], ["j","J","KEY_J",1], ["k","K","KEY_K",1],
         ["l","L","KEY_L",1], [";",":","KEY_SEMICOLON",1], ["'","\"","KEY_APOSTROPHE",1], ["Enter","Enter","KEY_ENTER",2.25]],
        deskShiftRow,
        deskBottom(0)
    ]
    readonly property var deskNumbers: [
        [hold(["Esc","Esc","KEY_ESC",1.5], "Tab", "KEY_TAB")].concat(
            digits.map((d, i) => hold([d, digitsShifted[i], "KEY_" + d, 1], "F" + (i + 1), "KEY_F" + (i + 1))),
            [hold(["-","_","KEY_MINUS",1], "F11", "KEY_F11"), hold(["=","+","KEY_EQUAL",1], "F12", "KEY_F12"),
             ["⌫","⌫","KEY_BACKSPACE",1.5]]),
        // Ins Home PgUp above Del End PgDn, like a desk keyboard's block
        [["Tab","Tab","KEY_TAB",1.75], sym("Ins","KEY_INSERT"), sym("Home","KEY_HOME"), sym("PgUp","KEY_PAGEUP"),
         sym("PrtSc","KEY_SYSRQ"), ["[","{","KEY_LEFTBRACE",1], ["]","}","KEY_RIGHTBRACE",1], ["\\","|","KEY_BACKSLASH",1],
         [";",":","KEY_SEMICOLON",1], ["'","\"","KEY_APOSTROPHE",1], ["`","~","KEY_GRAVE",1], ["/","?","KEY_SLASH",1],
         ["Enter","Enter","KEY_ENTER",2.25]],
        [["Shift","Shift","mod:shift",2], sym("Del","KEY_DELETE"), sym("End","KEY_END"), sym("PgDn","KEY_PAGEDOWN"),
         sym("(","shift:KEY_9"), sym(")","shift:KEY_0"), sym("_","shift:KEY_MINUS"), sym("+","shift:KEY_EQUAL"),
         sym("|","shift:KEY_BACKSLASH"), [",","<","KEY_COMMA",1], [".",">","KEY_DOT",1], ["size","size","size",1],
         ["","","KEY_UP",1], ["","","seethrough",1]],
        deskBottom(1)
    ]
    readonly property var deskRows: page === 0 ? deskLetters : deskNumbers

    // Phone layout (full width on a portrait screen, e.g. a phone streaming in portrait): 10 units wide,
    // 4 rows, numbers/symbols on two more pages like a phone keyboard:
    //   page 0 letters (hold the top row: 1-0) · 1 "?123" digits (hold: F1-F10) + common symbols + comma
    //   page 2 "=\<" the rest, Esc Tab Ctrl Alt, ◐ (also on the other pages), Home/End/PgUp/PgDn, F11 F12, arrows in the bottom-right corner
    //   the page key (bottom-left corner) cycles through all three
    // code "layer:N" switches page (KeyGrid itself); "shift:KEY_X" = that key with Shift (inputd), the label
    // is the character itself so the lock screen types it too. A key's [4]/[5] = what holding it types
    // (shown small in its corner). Ctrl/Alt/Super on a symbol page go back to letters (Ctrl, then C).
    // Back to letters when the keyboard closes.
    readonly property bool portrait: screenH > screenW
    readonly property bool phone: full && portrait
    property int page: 0
    // a desktop key (its label may be a Nerd Font glyph) with another width, without its Fn layer
    function dk(code, w) {
        for (const r of deskLetters.concat(deskNumbers)) for (const k of r) if (k[2] === code) { const a = k.slice(0, 4); a[3] = w; return a }
        return [code, code, code, w]
    }
    // one page key, same spot on every page: letters -> ?123 -> =\\< -> letters (labelled with the next page)
    readonly property var pageKey: [sym("?123","layer:1"), sym("=\\<","layer:2"), sym("ABC","layer:0")][page]
    function phoneBottom() {
        return [pageKey, dk("mod:meta", 1), dk("hide", 1), dk("KEY_SPACE", 3.5), dk("KEY_DOT", 1), dk("seethrough", 1),
                dk("KEY_ENTER", 1.5)]
    }
    readonly property var phoneRows: page === 1 ? [
        digits.map((d, i) => hold(sym(d, "KEY_" + d), "F" + (i + 1), "KEY_F" + (i + 1))),
        [sym("@","shift:KEY_2"), sym("#","shift:KEY_3"), sym("$","shift:KEY_4"), sym("_","shift:KEY_MINUS"),
         sym("&","shift:KEY_7"), sym("-","KEY_MINUS"), sym("+","shift:KEY_EQUAL"), sym("(","shift:KEY_9"),
         sym(")","shift:KEY_0"), sym("/","KEY_SLASH")],
        [sym("*","shift:KEY_8"), sym("\"","shift:KEY_APOSTROPHE"), sym("'","KEY_APOSTROPHE"),
         sym(":","shift:KEY_SEMICOLON"), sym(";","KEY_SEMICOLON"), sym("!","shift:KEY_1"), sym("?","shift:KEY_SLASH"),
         sym(",","KEY_COMMA"), dk("KEY_BACKSPACE", 2)],
        phoneBottom()
    ] : page === 2 ? [
        [dk("KEY_ESC", 1), sym("~","shift:KEY_GRAVE"), sym("`","KEY_GRAVE"), sym("|","shift:KEY_BACKSLASH"),
         sym("\\","KEY_BACKSLASH"), sym("^","shift:KEY_6"), sym("%","shift:KEY_5"), sym("=","KEY_EQUAL"),
         sym("[","KEY_LEFTBRACE"), sym("]","KEY_RIGHTBRACE")],
        [dk("KEY_TAB", 1), sym("{","shift:KEY_LEFTBRACE"), sym("}","shift:KEY_RIGHTBRACE"), sym("<","shift:KEY_COMMA"),
         sym(">","shift:KEY_DOT"), sym("Home","KEY_HOME"), sym("End","KEY_END"), sym("PgUp","KEY_PAGEUP"),
         sym("PgDn","KEY_PAGEDOWN"), sym("Del","KEY_DELETE")],
        // the up arrow sits right above the down arrow of the row below
        [dk("mod:ctrl", 1.5), dk("mod:alt", 1.5), dk("seethrough", 1), sym("F11","KEY_F11"), sym("F12","KEY_F12"),
         sym("Ins","KEY_INSERT"), dk("KEY_BACKSPACE", 1), dk("KEY_UP", 1), dk("KEY_ENTER", 1)],
        [pageKey, dk("mod:meta", 1), dk("hide", 1), dk("KEY_SPACE", 4), dk("KEY_LEFT", 1), dk("KEY_DOWN", 1), dk("KEY_RIGHT", 1)]
    ] : [
        ["q","w","e","r","t","y","u","i","o","p"].map((c, i) => hold(dk("KEY_" + c.toUpperCase(), 1), digits[i], "KEY_" + digits[i])),
        ["a","s","d","f","g","h","j","k","l"].map((c, i) => dk("KEY_" + c.toUpperCase(), i === 0 || i === 8 ? 1.5 : 1)),
        [dk("mod:shift", 1.5)].concat(["z","x","c","v","b","n","m"].map(c => dk("KEY_" + c.toUpperCase(), 1)),
                                      [dk("KEY_BACKSPACE", 1.5)]),
        phoneBottom()
    ]
    readonly property var rows: phone ? phoneRows : deskRows
    // controller: the key next to row r, column c in direction dir, as [row, column] (both keyboards)
    function keyCenter(r, c) {
        let u = 0
        for (let i = 0; i < c; i++) u += kw(rows[r][i])
        return u + kw(rows[r][c]) / 2
    }
    function step(r, c, dir) {
        r = Math.min(r, rows.length - 1); c = Math.min(c, rows[r].length - 1)   // the page may have changed
        const n = rows[r].length
        if (dir === "left")  return [r, (c + n - 1) % n]
        if (dir === "right") return [r, (c + 1) % n]
        if (dir !== "up" && dir !== "down") return [r, c]
        const x = keyCenter(r, c)
        const to = (r + (dir === "up" ? rows.length - 1 : 1)) % rows.length
        let best = 0, bd = 1e9
        for (let i = 0; i < rows[to].length; i++) {
            const d = Math.abs(keyCenter(to, i) - x)
            if (d < bd) { bd = d; best = i }
        }
        return [to, best]
    }
    function rowH(i) { return keyH }
    // a key was tapped: page switches are handled here, everything else by the host
    function press(k) {
        if (k[2].startsWith("layer:")) { page = +k[2].slice(6); return false }
        const r = kb.press(k)
        if (phone && page !== 0 && k[2].startsWith("mod:") && k[2] !== "mod:shift") page = 0
        if (page !== 0 && k[2] === "KEY_SPACE") page = 0   // space ends a number / symbol run, like a phone
        return r
    }

    readonly property real gap: 7
    readonly property real unit: width / rowUnits
    // phone layout: taller than wide (~25% of a 1080x2316 screen)
    readonly property real keyH: phone ? Math.round(Math.min(unit * 1.3, (screenH * 0.4 - 3 * gap - 10) / 4))
        : full
        ? Math.round(Math.min(unit * 0.8, (screenH * 0.56 - 4 * gap - 10) / 5))
        : Math.round(unit * 0.68)    // 54 px at the small size
    readonly property real textScale: Math.max(1, keyH / 54)
    readonly property real keyAlpha: [1, 0.55, 0.15][kb.clarity]

    Column {
        id: col
        width: board.width
        spacing: board.gap

        Text {
            visible: (board.kb.error || "") !== ""
            text: "Keyboard can't type: " + board.kb.error + " (needs write access to /dev/uinput: the input group)"
            color: theme.caution; font.family: theme.fontMain; font.pixelSize: 13
        }

        Repeater {
            model: board.rows
            Item {
                id: rowItem
                required property var modelData
                required property int index
                readonly property int rowIndex: index
                width: board.width
                height: board.rowH(rowItem.rowIndex)
                Repeater {
                    model: rowItem.modelData
                    Rectangle {
                        id: key
                        required property var modelData
                        required property int index
                        readonly property var kb: board.kb
                        readonly property bool picked: kb.selRow === rowItem.rowIndex && kb.selCol === index
                        readonly property string kcode: modelData[2]
                        readonly property bool isMod: modelData[2].startsWith("mod:")
                        readonly property int modLevel: !isMod ? 0
                            : modelData[2] === "mod:meta" && kb.padSuper ? 2 : kb.modState(modelData[2].slice(4))
                        readonly property bool repeats: ["KEY_BACKSPACE","KEY_DELETE","KEY_LEFT","KEY_RIGHT","KEY_UP",
                                                         "KEY_DOWN","KEY_SPACE"].indexOf(kcode) >= 0
                        readonly property real start: { let u = 0; for (let i = 0; i < index; i++) u += board.kw(rowItem.modelData[i]); return u }
                        x: start * board.unit + board.gap / 2
                        width: board.kw(modelData) * board.unit - board.gap
                        height: rowItem.height
                        radius: 2
                        color: key.down ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.45)
                             : modLevel === 2 ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.55)
                             : modLevel === 1 ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.28)
                             : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b,
                                       (isMod || modelData[3] > 1 ? 0.11 : 0.07) * board.keyAlpha)
                        border.width: picked ? 3 : 1
                        border.color: picked ? theme.color1
                                    : Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, modLevel ? 0.7 : [0.18, 0.24, 0.15][kb.clarity])
                        Text {
                            id: keyLabel
                            anchors.centerIn: parent
                            text: key.modelData[2] === "size" ? key.kb.size.charAt(0).toUpperCase() + key.kb.size.slice(1)
                                : key.kb.shifted ? key.modelData[1] : key.modelData[0]
                            color: theme.foreground
                            style: key.kb.seeThrough ? Text.Outline : Text.Normal
                            opacity: [1, 0.7, 0.2][key.kb.clarity]
                            // ◐ turns with the level: ◐ solid, half-turned dim, ◑ see-through (no highlight)
                            transform: [
                                Scale {
                                    origin.x: keyLabel.width / 2
                                    xScale: key.modelData[2] === "seethrough" && key.kb.seeThrough ? -1 : 1
                                },
                                Rotation {
                                    origin.x: keyLabel.width / 2; origin.y: keyLabel.height / 2
                                    angle: key.modelData[2] === "seethrough" && key.kb.dim ? 90 : 0
                                }
                            ]
                            styleColor: theme.background
                            font.family: text.length === 1 && text.charCodeAt(0) > 0x2000 ? theme.fontMono : theme.fontMain
                            // word labels (Shift, Super…) shrink to fit narrow keys (portrait); ~0.82 em per glyph (Monocraft is wide)
                            font.pixelSize: Math.round(text.length > 1
                                ? Math.max(11, Math.min(15 * board.textScale, (parent.width - 12) / (text.length * 0.82)))
                                : 20 * board.textScale)
                        }
                        // touch / mouse is handled by `touch` below (one handler for all fingers)
                        readonly property bool isKey: true
                        property bool down: false
                        property bool repeated: false
                        // holding a key with a hold value ([4]/[5]) types that instead ([6] with Shift, lock screen)
                        readonly property bool holdAlt: !!modelData[5] && !repeats
                        function hold() {
                            down = true; repeated = false
                            if (repeats) { rep.interval = 420; rep.start() }
                            if (holdAlt) longT.start()
                            if (modelData[2] === "seethrough") kb.peekStart(key)
                        }
                        function release() {
                            down = false; rep.stop(); longT.stop()
                            kb.peekEnd(key)
                        }
                        Timer {
                            id: longT
                            interval: 380
                            onTriggered: { key.repeated = true; board.press([key.modelData[4], key.modelData[6] || key.modelData[4], key.modelData[5], 1]) }
                        }
                        Text {    // what holding types, small in the top-right corner
                            visible: key.holdAlt
                            anchors { top: parent.top; right: parent.right; topMargin: 4; rightMargin: 6 }
                            text: (key.kb.shifted && key.modelData[6]) || key.modelData[4] || ""
                            color: theme.foreground
                            opacity: [0.5, 0.4, 0.15][key.kb.clarity]
                            font.family: theme.fontMain
                            font.pixelSize: Math.round(11 * board.textScale)
                        }
                        Timer {   // hold to repeat (Backspace, arrows, space): first one after 420 ms
                            id: rep
                            interval: 420; repeat: true
                            onTriggered: { key.repeated = true; interval = 55; key.kb.send(key.kcode) }
                        }
                    }
                }
            }
        }
    }

    // All fingers (and the mouse) go through this one handler: each finger types the key it landed
    // on when it lifts (so fast overlapping typing works), unless 3+ fingers were down together:
    // that's a gesture (touchtap's keyboard tap, lisgd swipes), and nothing is typed.
    MultiPointTouchArea {
        id: touch
        anchors.fill: parent
        maximumTouchPoints: 10
        mouseEnabled: true
        property var held: ({})      // pointId -> key
        property int count: 0        // fingers down now
        property bool gesture: false // 3+ fingers since the first one landed
        function keyAt(x, y) {
            const row = col.childAt(x, y)
            if (!row) return null
            const k = row.childAt(x - row.x, y - row.y)
            return k && k.isKey ? k : null
        }
        function dropAll() { for (const id in held) held[id].release(); held = {} }
        onPressed: points => {
            count += points.length
            if (count >= 3) gesture = true
            if (gesture) { dropAll(); return }
            for (const p of points) {
                const k = keyAt(p.x, p.y)
                if (k) { held[p.pointId] = k; k.hold() }
            }
        }
        onReleased: points => {
            count = Math.max(0, count - points.length)
            for (const p of points) {
                const k = held[p.pointId]
                if (!k) continue
                delete held[p.pointId]
                const typed = k.repeated
                k.release()
                if (!typed && !gesture) board.press(k.modelData)
            }
            if (count === 0) gesture = false
        }
        onCanceled: points => {
            count = Math.max(0, count - points.length)
            for (const p of points) if (held[p.pointId]) { held[p.pointId].release(); delete held[p.pointId] }
            if (count === 0) gesture = false
        }
    }
}
