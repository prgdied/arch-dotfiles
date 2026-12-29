import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick.Effects

// Touch mode action sheet: a full-screen grid of big niri actions, pulled down with a
// one-finger swipe from the top edge (lisgd, see scripts/touch-mode.sh). Exists only while
// touch mode is on; tapping a button runs it and closes the sheet, tapping empty space closes it.
//   qs ipc call touch sheet        toggle the sheet
//   qs ipc call touch setActive true|false [OUTPUT]   (touch-mode.sh)
Scope {
    id: root
    property bool active: false
    property bool open: false
    // pinned (pin in the sheet's corner, X on a controller, or hold ☰): window actions keep the sheet open, so several moves/resizes can be
    // done in a row; tap outside it (or the gesture) to close. Ends when the sheet closes.
    property bool pinned: false
    property real closedAt: 0
    property bool showHelp: false
    onOpenChanged: if (!open) { showHelp = false; sel = -1; pinned = false; peek = false; closedAt = Date.now(); openOn = "" }
    property string outputName: ""   // set by touch-mode.sh: touch mode's screens, comma-separated
    property string openOn: ""       // the screen whose ☰ was tapped (until the sheet closes)
    property string handleOutputs: "*"   // touch-mode.sh HANDLE: screens with a ☰ ("*" all, "-" none)

    // where the sheet opens: the tapped ☰'s screen; else the focused screen if touch mode is on there,
    // else touch mode's first screen. Opened with a controller (or touch mode off): the focused one.
    property bool byPad: false
    readonly property var targetScreen: {
        let focused = ""
        const ws = niriIpc.workspaces || []
        for (let i = 0; i < ws.length; i++) if (ws[i].is_focused) { focused = ws[i].output; break }
        const name = (!active || byPad || outputName === "") ? focused
                   : openOn !== "" ? openOn : theme.touchPick(focused)
        for (let i = 0; i < Quickshell.screens.length; i++)
            if (Quickshell.screens[i].name === name) return Quickshell.screens[i]
        return Quickshell.screens[0]
    }

    Process {
        id: appsProc
        property bool oskWasShown: false
        // through rofi-launcher.sh like every other way in (icon-only tabs on a portrait screen); it waits
        // for rofi, so running == rofi open
        property bool withOsk: false     // launcher(): the script also opens the keyboard, above rofi
        environment: ({ ROFI_OSK: withOsk ? "open" : "" })
        command: ["sh", "-c", "exec \"$HOME/scripts/quickshell/rofi-launcher.sh\" -location 2 -yoffset 30"]
        onRunningChanged: if (!running && !oskWasShown) osk.shown = false
    }
    // the bar's Arch icon tapped on a touch-mode screen: rofi at the top + the keyboard in its last used size
    // (OSK_SIZE). Tapped again: both close. A keyboard that was already open stays.
    function launcher() {
        open = false
        if (appsProc.running) { Quickshell.execDetached(["pkill", "-x", "rofi"]); return }
        appsProc.oskWasShown = osk.shown
        appsProc.withOsk = true
        appsProc.running = true
    }
    // once rofi is up, an already open keyboard is mapped again so it stacks above rofi
    Timer { id: raiseOsk; interval: 350; onTriggered: if (appsProc.running && osk.shown) osk.raise() }

    readonly property var touchScreens: {
        const l = []
        for (let i = 0; i < Quickshell.screens.length; i++)
            if (theme.isTouch(Quickshell.screens[i].name)) l.push(Quickshell.screens[i])
        return l
    }
    readonly property var handleScreens: {
        if (handleOutputs === "*") return touchScreens
        const want = handleOutputs.split(",")
        return touchScreens.filter(sc => want.indexOf(sc.name) >= 0)
    }

    // ---- controller (Controller.qml): a highlight moved with the D-pad / stick
    // grid: row * 5 + col. Controls page: 0-4 tabs, 100+ rows, 10-13 Back / Reset / Edit binds / Options;
    // picker: 200+ actions, 300 Cancel, 301 Default
    property int sel: -1

    // ---- "Gestures & controls" page: what every gesture / button does, per mode (scripts/input/binds.py)
    property var binds: ({ tabs: [], changed: 0, osd: "", picks: {}, slots: {} })
    property int helpTab: 0
    readonly property var helpRows: binds.tabs.length > helpTab ? binds.tabs[helpTab].rows : []
    function refreshBinds() { bindsProc.running = true }
    Process {
        id: bindsProc
        command: ["python3", Quickshell.env("HOME") + "/scripts/input/binds.py", "json"]
        stdout: StdioCollector {
            onStreamFinished: { try { root.binds = JSON.parse(text) } catch (err) { console.warn("binds:", err) } }
        }
    }
    Process { id: bindsSet; onExited: root.refreshBinds() }     // binds.py set / reset
    function bindsCmd(args) {
        bindsSet.command = ["python3", Quickshell.env("HOME") + "/scripts/input/binds.py"].concat(args)
        bindsSet.running = true
    }
    Component.onCompleted: refreshBinds()
    onShowHelpChanged: {
        editSlot = ""; resetArmed = false
        if (showHelp) {
            refreshBinds()
            // the mode you came from: touch -> Touch; a controller -> Mouse mode if it's on, else Sheet
            helpTab = !byPad ? 0 : pad.mouse ? 3 : 1
            if (byPad) sel = helpTab
        } else if (sel >= 0) sel = 14    // back on the grid: the Controls button
    }

    // tap-to-rebind: tap a changeable row -> pick its action (options like the stick swap just flip)
    property string editSlot: ""
    readonly property var editInfo: editSlot !== "" ? (binds.slots[editSlot] || null) : null
    readonly property var editPicks: editInfo ? (binds.picks[editInfo.kind] || []) : []
    function startEdit(row) {
        const slot = row[3] || ""
        const info = slot !== "" ? binds.slots[slot] : null
        if (!info) return
        if (info.kind === "option") {
            const v = info.values, i = v.indexOf(info.current)
            bindsCmd(["set", slot, v[(i + 1) % v.length]])
            return
        }
        editSlot = slot
        if (byPad) sel = 200 + Math.max(0, editPicks.findIndex(p => p[0] === info.current))
    }
    function endEdit() {
        const i = helpRows.findIndex(r => r[3] === editSlot)
        editSlot = ""
        if (byPad) sel = i >= 0 ? 100 + i : helpTab
    }
    function pick(action) {
        if (action === null) bindsCmd(["reset", editSlot])
        else bindsCmd(["set", editSlot, action])
        endEdit()
    }
    // Reset: first tap arms it ("tap again"), a second one within 3 s resets every bind
    property bool resetArmed: false
    Timer { id: resetTimer; interval: 3000; onTriggered: root.resetArmed = false }
    function resetAll() {
        if (!resetArmed) { resetArmed = true; resetTimer.restart(); return }
        resetArmed = false; resetTimer.stop()
        bindsCmd(["reset"])
    }

    // ◐ like the keyboard's: solid / dim / see-through; held (R-stick click on a controller, or
    // the ◐ in the corner) = hidden until released
    property int clarity: 0
    property bool peek: false
    Timer { id: peekTimer; interval: 350; onTriggered: root.peek = true }
    function clarityDown() { peekTimer.restart() }
    function clarityUp() { if (peek) peek = false; else clarity = (clarity + 1) % 3; peekTimer.stop() }

    function padOpen() { if (open) { open = false; return } byPad = true; sel = 0; open = true }
    function padNav(dir) {
        if (sel < 0) { sel = 0; return }
        if (showHelp) { helpNav(dir); return }
        const n = sections.length, r = Math.floor(sel / 5), c = sel % 5
        if (dir === "left")  sel = r * 5 + (c + 4) % 5
        if (dir === "right") sel = r * 5 + (c + 1) % 5
        if (dir === "up")    sel = ((r + n - 1) % n) * 5 + c
        if (dir === "down")  sel = ((r + 1) % n) * 5 + c
    }
    function helpNav(dir) {
        const n = helpRows.length, m = editPicks.length
        if (editSlot !== "") {                       // picker: 4 columns, then Cancel / Default
            if (sel >= 300) {
                if (dir === "left" || dir === "right") sel = sel === 300 ? 301 : 300
                else if (dir === "up") sel = 200 + m - 1
            } else {
                const i = Math.max(0, sel - 200)
                if (dir === "left"  && i % 4 > 0) sel--
                if (dir === "right" && i % 4 < 3 && i + 1 < m) sel++
                if (dir === "up"    && i >= 4) sel -= 4
                if (dir === "down")  sel = i + 4 < m ? sel + 4 : 300
            }
            return
        }
        if (sel < 5) {                               // tabs
            if (dir === "left" || dir === "right") { sel = (sel + (dir === "left" ? 4 : 1)) % 5; helpTab = sel }
            else if (dir === "down") sel = n > 0 ? 100 : 10
        } else if (sel >= 100) {                     // rows, 2 columns
            const i = sel - 100
            if (dir === "left"  && i % 2 === 1) sel--
            if (dir === "right" && i % 2 === 0 && i + 1 < n) sel++
            if (dir === "up")   sel = i >= 2 ? sel - 2 : helpTab
            if (dir === "down") sel = i + 2 < n ? sel + 2 : 10
        } else {                                     // bottom buttons
            if (dir === "left")  sel = sel === 10 ? 13 : sel - 1
            if (dir === "right") sel = sel === 13 ? 10 : sel + 1
            if (dir === "up")    sel = n > 0 ? 100 + n - 1 : helpTab
        }
    }
    function helpPress() {
        if (editSlot !== "") {
            if (sel === 300) endEdit()
            else if (sel === 301) pick(null)
            else if (sel >= 200 && sel - 200 < editPicks.length) pick(editPicks[sel - 200][0])
        } else if (sel >= 100) { if (sel - 100 < helpRows.length) startEdit(helpRows[sel - 100]) }
        else if (sel >= 10) helpAction(["back", "reset", "binds", "options"][sel - 10])
    }
    function padButton(b) {
        if (b === "rs") { clarityDown(); return }
        if (b === "rs_up") { clarityUp(); return }
        if (b === "a" && sel >= 0) {
            if (showHelp) helpPress()
            else activate(sections[Math.floor(sel / 5)].items[sel % 5][2])
        } else if (b === "b") { if (editSlot !== "") endEdit(); else if (showHelp) showHelp = false; else open = false }
        else if (b === "y") activate("keyboard")
        else if (b === "x") pinned = !pinned
        else if (b === "start" || b === "select") open = false
        else if (showHelp && editSlot === "" && (b === "lt" || b === "rt")) {   // flip through the modes
            helpTab = (helpTab + (b === "lt" ? 4 : 1)) % 5
            if (sel < 5 || sel >= 100) sel = helpTab
        }
    }
    function activate(action) {
        if (action === "help") showHelp = true
        else if (action === "close") {
            // full-screen overlays first (skwd's wallpaper picker ignores touch, rofi), else the window
            // by id: the active window on the sheet's screen. niri's focus can be somewhere else by now
            // (mouse mode: focus-follows-mouse moves it as the pointer crosses windows / screens)
            const id = windowOnScreen()
            if (!pinned) open = false
            Quickshell.execDetached(["sh", "-c", "pkill -x skwd-wall-v2 || pkill -x rofi || niri msg action close-window"
                                     + (id !== null ? " --id " + id : "")])
        }
        else if (action === "apps") {
            // rofi at the top, scrolled by touch as usual; bring up the keyboard (3-finger tap, Y on a
            // controller) to type an app's name. A keyboard opened while rofi was up closes with it.
            open = false
            if (appsProc.running) { Quickshell.execDetached(["pkill", "-x", "rofi"]); return }
            osk.byPad = byPad
            appsProc.oskWasShown = osk.shown
            appsProc.withOsk = false
            appsProc.running = true
            raiseOsk.restart()
        }
        else if (action === "screenshot") {
            open = false   // the script waits for the fade-out, then lets you tap a screen or drag a box
            Quickshell.execDetached(["sh", "-c", "\"$HOME/scripts/touch-screenshot.sh\""])
        }
        else if (action === "keyboard") { open = false; osk.byPad = byPad; osk.shown = !osk.shown }
        else if (action === null) {
            open = false
            Quickshell.execDetached(["sh", "-c", "\"$HOME/scripts/touch-mode.sh\" toggle"])
        } else run(action)
    }
    // the active window of the workspace shown on the sheet's screen (null: none / unknown)
    function windowOnScreen() {
        const out = targetScreen ? targetScreen.name : ""
        const ws = (niriIpc.workspaces || []).find(w => w.output === out && w.is_active)
        return ws && ws.active_window_id != null ? ws.active_window_id : null
    }
    function helpAction(a) {
        if (a === "back") showHelp = false
        else if (a === "reset") resetAll()
        else {
            open = false
            Quickshell.execDetached(["sh", "-c", "\"$HOME/scripts/touch-mode.sh\" " + (a === "binds" ? "binds" : "options")])
        }
    }

    // A shell reload resets this component; pick touch mode back up from touch-mode.sh's state file
    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/touch-mode/on"
        printErrors: false
        onLoaded: {
            const f = text().trim().split(" ")
            if (f[0] !== "") {
                root.outputName = f[0]; root.active = true; theme.touchOutput = f[0]
                if (f.length > 1 && parseFloat(f[1]) > 0) theme.touchBarScale = parseFloat(f[1])
                if (f.length > 2) theme.touchBarWidgets = f[2]
                root.handleOutputs = f.length > 3 ? f[3] : "*"
            }
        }
    }

    IpcHandler {
        target: "touch"
        // the top-edge swipe: a toggle. A swipe that starts on the open sheet's "tap outside" area closes
        // it through that tap too, so ignore the toggle right after a close (it would reopen it)
        function sheet(): void {
            if (!root.active) return
            if (!root.open && Date.now() - root.closedAt < 500) return
            if (!root.open) root.byPad = false
            root.open = !root.open
        }
        function help(): void { if (root.active) { root.open = true; root.showHelp = true } }
        function close(): void { root.open = false }
        function launcher(): void { root.launcher() }     // same as tapping the Arch icon in touch mode
        function setActive(on: bool, output: string): void {
            if (output !== "") root.outputName = output
            root.active = on
            theme.touchOutput = on ? root.outputName : ""   // bigger bar on those outputs only
            if (!on) root.open = false
        }
        function isActive(): bool { return root.active }
        function setHandles(list: string): void { root.handleOutputs = list === "" ? "*" : list }
        function setBarScale(scale: real): void { if (scale > 0) theme.touchBarScale = scale }
        function setBarWidgets(mode: string): void { theme.touchBarWidgets = mode }
        function debug(): string {
            let out = "touchOutput=" + theme.touchOutput + " outputName=" + root.outputName
            for (let i = 0; i < Quickshell.screens.length; i++) {
                const sc = Quickshell.screens[i]
                out += " | " + sc.name + ": scale " + theme.barScaleFor(sc) + " h " + theme.barHeightFor(sc)
            }
            return out
        }
    }

    function run(args) {
        Quickshell.execDetached(["niri", "msg", "action"].concat(args))
        if (!pinned) open = false
    }

    // 5 rows x 5 buttons: [glyph, label, niri action args] (null = exit touch mode)
    readonly property var sections: [
        { title: "Window", items: [
            ["", "Close", "close"],
            ["", "Fullscreen", ["fullscreen-window"]],
            ["", "Float / tile", ["toggle-window-floating"]],
            ["", "Center", ["center-column"]],
            ["\uf030", "Screenshot", "screenshot"] ] },
        { title: "Width", items: [
            ["⅓", "One third", ["set-column-width", "33.333%"]],
            ["½", "Half", ["set-column-width", "50%"]],
            ["⅔", "Two thirds", ["set-column-width", "66.667%"]],
            ["", "Full width", ["maximize-column"]],
            ["", "Fill space", ["expand-column-to-available-width"]] ] },
        { title: "Size & columns", items: [
            ["", "Narrower", ["set-column-width", "-10%"]],
            ["", "Wider", ["set-column-width", "+10%"]],
            ["", "Into left col", ["consume-or-expel-window-left"]],
            ["", "Into right col", ["consume-or-expel-window-right"]],
            ["", "Controls", "help"] ] },
        { title: "Move", items: [
            ["", "To workspace ↑", ["move-column-to-workspace-up"]],
            ["", "To workspace ↓", ["move-column-to-workspace-down"]],
            ["", "To monitor ←", ["move-column-to-monitor-left"]],
            ["", "To monitor →", ["move-column-to-monitor-right"]],
            ["", "Keyboard", "keyboard"] ] },
        { title: "Go", items: [
            ["", "Workspace ↑", ["focus-workspace-up"]],
            ["", "Workspace ↓", ["focus-workspace-down"]],
            ["", "Overview", ["toggle-overview"]],
            ["", "Apps", "apps"],
            ["", "Exit touch", null] ] }
    ]

    // Small handle in the top-right corner of every touch-mode screen: tap = open the sheet there
    // (Android takes edge swipes for itself, so a tap target is the reliable way in)
    Variants {
      model: root.handleScreens
      PanelWindow {
        id: handleWin
        required property var modelData
        screen: modelData
        visible: root.active && !root.open
        anchors { top: true; right: true }
        implicitWidth: 96
        implicitHeight: 60
        WlrLayershell.layer:         WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace:     "quickshell-touch-handle"
        color: "transparent"
        Rectangle {
            anchors { fill: parent; margins: 6 }
            radius: 2
            // just the icon; the whole 96x60 corner stays the tap target
            color: "transparent"
            Text {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: 18   // icon tucked toward the corner; tap area unchanged
                anchors.verticalCenterOffset: -6
                text: "\uf0c9"
                color: theme.foreground
                style: Text.Outline
                styleColor: Qt.rgba(theme.background.r, theme.background.g, theme.background.b, 0.8)
                opacity: handleTap.pressed ? 0.3 : 0.6   // pressed: dims (no box, the button is invisible)
                font.family: theme.fontMono
                font.pixelSize: 26
            }
            MouseArea {
                id: handleTap; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                pressAndHoldInterval: 450
                onClicked: { root.byPad = false; root.openOn = handleWin.modelData.name; root.open = true }
                onPressAndHold: {   // pinned sheet
                    root.byPad = false; root.openOn = handleWin.modelData.name; root.pinned = true; root.open = true
                }
            }
        }
      }
    }

    PanelWindow {
        id: win
        screen: root.targetScreen
        visible: swipe.shown   // stays up until the wipe-out is done
        Wipe { id: swipe; w: sheet.width; h: sheet.height }
        Connections { target: root; function onOpenChanged() { root.open ? swipe.open() : swipe.close() } }
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.layer:         WlrLayer.Overlay
        // pinned: only the sheet takes input; clicks / taps around it reach the windows (mouse mode on a
        // controller, or touch), and keyboard focus stays with them
        WlrLayershell.keyboardFocus: root.open && !root.pinned ? WlrKeyboardFocus.Exclusive
                                   : root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: root.pinned ? pinnedMask : null
        Region { id: pinnedMask; item: sheet }
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace:     "quickshell-touch-sheet"
        color: "transparent"


        // no dimming; a tap anywhere outside the sheet closes it
        MouseArea { anchors.fill: parent; onClicked: root.open = false }

        Item {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: root.open = false
        }

        readonly property int btnW: 150
        readonly property int btnH: 92
        readonly property int gap:  12

        Rectangle {
            id: sheet
            // centred in the space above the bar; on small screens it shrinks to fit that space
            readonly property real barH: theme.barHeightFor(root.targetScreen)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -barH / 2
            width:  col.implicitWidth + 40
            height: col.implicitHeight + 26
            radius: 5    // matches rofi + niri windows (5px surfaces, 2px elements inside them)
            // ◐ levels like the keyboard's: panel solid / dim / gone, content full / dim / faint
            color: Qt.rgba(theme.background.r, theme.background.g, theme.background.b, [0.97, 0.45, 0][root.clarity])
            border.width: 1
            border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, (root.pinned ? 0.9 : 0.35) * [1, 0.7, 0.4][root.clarity])
            opacity: root.peek ? 0 : 1
            // pin toggle in the top-right corner (tap / click, X on a controller): pinned = window
            // actions keep the sheet open. Unpinned: faint outline pin; pinned: filled pin in the
            // accent colour + brighter border. Opened by controller: an "X" hint left of it.
            Item {
                z: 10
                anchors { top: parent.top; right: parent.right }
                width: pinRow.implicitWidth + 64; height: 34
                // ◐ (tap: solid / dim / see-through, hold: hide while held), left of the pin
                Text {
                    id: clarityIcon
                    anchors { right: pinRow.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    text: "◐"
                    // like the keyboard's: turned for dim, mirrored for see-through, always the same grey
                    // (it sits outside the faded content, so it would otherwise look brighter)
                    transform: [
                        Scale { origin.x: clarityIcon.width / 2; xScale: root.clarity === 2 ? -1 : 1 },
                        Rotation { origin.x: clarityIcon.width / 2; origin.y: clarityIcon.height / 2
                                   angle: root.clarity === 1 ? 90 : 0 }
                    ]
                    color: theme.foreground
                    opacity: clarityTap.pressed ? 0.6 : 0.3
                    font.family: theme.fontMono; font.pixelSize: 18
                    MouseArea {
                        id: clarityTap; cursorShape: Qt.PointingHandCursor
                        anchors { fill: parent; margins: -8 }
                        onPressed: root.clarityDown()
                        onReleased: root.clarityUp()
                        onCanceled: { root.peek = false; peekTimer.stop() }
                    }
                }
                Row {
                    id: pinRow
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    Text {
                        visible: root.byPad
                        anchors.verticalCenter: parent.verticalCenter
                        text: pad.label("X")
                        color: theme.color1
                        font.family: theme.fontMono; font.pixelSize: 15; font.bold: true
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: String.fromCodePoint(root.pinned ? 0xf0403 : 0xf0931)   // md pin / pin-outline
                        color: root.pinned ? theme.color1 : theme.foreground
                        opacity: pinTap.pressed ? 0.6 : root.pinned ? 1 : 0.3
                        font.family: theme.fontMono; font.pixelSize: 18
                    }
                }
                MouseArea { id: pinTap; cursorShape: Qt.PointingHandCursor; anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                            width: pinRow.implicitWidth + 24; onClicked: root.pinned = !root.pinned }
            }
            // fits small screens (Steam Deck, laptops): shrink, never grow
            readonly property real fit: Math.min(1, (win.height - barH - 24) / height, (win.width - 24) / width)
            scale: fit
            // niri-style diagonal wipe in / out (Wipe.qml), like windows opening and closing
            layer.enabled: swipe.active
            layer.effect: MultiEffect {
                maskEnabled: true; maskSource: swipe.mask; maskThresholdMin: 0.5; maskSpreadAtMin: 0.02
            }

            // swallow taps between buttons so they don't close the sheet
            MouseArea { anchors.fill: parent }

            Column {
                id: col
                opacity: [1, 0.7, 0.2][root.clarity]
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 18
                spacing: 10
                readonly property real gridW: 5 * win.btnW + 4 * win.gap

                // "Gestures & controls": tabs per mode (touch, sheet, keyboard, mouse, mouse + menu),
                // rows from binds.py json; changed binds in the accent colour. Tap a row (A on a
                // controller) to change it: a picker replaces the rows.
                Column {
                    visible: root.showHelp
                    width: col.gridW
                    spacing: 8
                    Text {
                        text: root.editInfo ? pad.relabel(root.editInfo.label) + ":  pick what it does"
                              : "Gestures & controls" + (root.binds.changed > 0 ? "   ·   " + root.binds.changed + " changed" : "")
                                + "   ·   tap a row to change it"
                                // with mouse mode on the triggers click: the D-pad on the tab row switches then
                                + (root.byPad && !pad.mouse ? "   ·   LT / RT: switch mode" : "")
                        color: theme.color1; font.family: theme.fontMain; font.pixelSize: 14
                    }
                    Row {
                        visible: root.editSlot === ""
                        spacing: win.gap
                        Repeater {
                            model: root.binds.tabs
                            Rectangle {
                                required property var modelData
                                required property int index
                                width: (col.gridW - 4 * win.gap) / 5; height: 44; radius: 2
                                color: root.helpTab === index ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.3)
                                                              : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.07)
                                border.width: root.sel === index ? 3 : 0
                                border.color: theme.color1
                                Text { anchors.centerIn: parent; text: modelData.title; color: theme.foreground
                                       font.family: theme.fontMain; font.pixelSize: 14; font.bold: root.helpTab === index }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.helpTab = index }
                            }
                        }
                    }
                    Grid {
                        visible: root.editSlot === ""
                        columns: 2
                        columnSpacing: win.gap; rowSpacing: 5
                        Repeater {
                            model: root.helpRows
                            Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool editable: (modelData[3] || "") !== ""
                                width: (col.gridW - win.gap) / 2; height: 40; radius: 2
                                color: rowArea.pressed && editable ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.3)
                                                                    : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.07)
                                border.width: root.sel === 100 + index ? 3 : editable ? 1 : 0
                                border.color: root.sel === 100 + index ? theme.color1 : Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.22)
                                Text { anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                                       width: parent.width * 0.48; elide: Text.ElideRight
                                       text: pad.relabel(modelData[0]); color: theme.foreground; font.family: theme.fontMain; font.pixelSize: 13 }
                                Text { anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                                       width: parent.width * 0.48; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                                       text: (modelData[2] ? "• " : "") + modelData[1]
                                       color: modelData[2] ? theme.color1 : theme.color4
                                       font.family: theme.fontMain; font.pixelSize: 13 }
                                MouseArea { id: rowArea; anchors.fill: parent; cursorShape: editable ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.startEdit(modelData) }
                            }
                        }
                    }
                    // the picker: every action this slot can take (✓ = now, "default" marked)
                    Grid {
                        visible: root.editSlot !== ""
                        columns: 4
                        columnSpacing: win.gap; rowSpacing: 5
                        Repeater {
                            model: root.editPicks
                            Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool current: root.editInfo && root.editInfo.current === modelData[0]
                                width: (col.gridW - 3 * win.gap) / 4; height: 40; radius: 2
                                color: pickArea.pressed || current ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.3)
                                                                   : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.07)
                                border.width: root.sel === 200 + index ? 3 : 0
                                border.color: theme.color1
                                Text { anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                       verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
                                       text: (current ? "✓ " : "") + modelData[1]
                                             + (root.editInfo && root.editInfo.default === modelData[0] ? "  (default)" : "")
                                       color: theme.foreground; font.family: theme.fontMain; font.pixelSize: 13 }
                                MouseArea { id: pickArea; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.pick(modelData[0]) }
                            }
                        }
                    }
                    Row {
                        spacing: win.gap
                        Repeater {
                            model: root.editSlot !== ""
                                   ? [["   Cancel", "cancel", 300], ["   Default", "default", 301]]
                                   : [["   Back", "back", 10],
                                      [root.resetArmed ? "Tap again to reset all" : "   Reset all", "reset", 11],
                                      ["   Edit binds", "binds", 12], ["   Options", "options", 13]]
                            Rectangle {
                                required property var modelData
                                required property int index
                                border.width: root.sel === modelData[2] ? 3 : 0
                                border.color: theme.color1
                                width: root.editSlot !== "" ? (col.gridW - win.gap) / 2 : (col.gridW - 3 * win.gap) / 4
                                height: 56; radius: 2
                                color: rowTap.pressed || (modelData[1] === "reset" && root.resetArmed)
                                       ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.35)
                                       : Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.15)
                                Text { anchors.centerIn: parent; text: modelData[0]; color: theme.foreground; font.family: theme.fontMain; font.pixelSize: 15 }
                                MouseArea {
                                    id: rowTap; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData[1] === "cancel") root.endEdit()
                                        else if (modelData[1] === "default") root.pick(null)
                                        else root.helpAction(modelData[1])
                                    }
                                }
                            }
                        }
                    }
                }

                Repeater {
                    model: root.showHelp ? [] : root.sections
                    Column {
                        id: sectionCol
                        spacing: 5
                        required property var modelData
                        required property int index
                        Text {
                            text: modelData.title
                            color: theme.color1
                            font.family: theme.fontMain
                            font.pixelSize: 14
                        }
                        Row {
                            spacing: win.gap
                            Repeater {
                                model: modelData.items
                                Rectangle {
                                    required property var modelData
                                    required property int index
                                    readonly property bool picked: root.sel === sectionCol.index * 5 + index
                                    width: win.btnW
                                    height: win.btnH
                                    radius: 2
                                    color: tap.pressed ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.35)
                                                       : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.07)
                                    border.width: picked ? 3 : 1
                                    border.color: picked ? theme.color1 : Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.22)
                                    Column {
                                        anchors.centerIn: parent
                                        spacing: 8
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: modelData[0]
                                            color: theme.foreground
                                            font.family: theme.fontMono
                                            font.pixelSize: 28
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: modelData[2] === null && !root.active ? "Touch mode" : modelData[1]
                                            color: theme.foreground
                                            font.family: theme.fontMain
                                            font.pixelSize: 12
                                        }
                                    }
                                    MouseArea {
                                        id: tap
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.activate(modelData[2])
                                    }
                                }
                            }
                        }
                    }
                }

                // live stats: the bar's hardware widgets (same icons, same tap actions)
                Item {
                    width: col.gridW; height: 40
                    Row {
                        anchors.centerIn: parent
                        spacing: 14
                        Repeater {
                            model: [
                                ["\uF2C8", SysStats.tempAvailable ? SysStats.tempC + "\u00B0" : "", SysStats.tempC >= 90, 17, null],
                                ["\uF4BC", "CPU " + SysStats.cpuPct + "%", SysStats.cpuPct >= 90, 17, ["foot", "bash", "-ic", "btop"]],
                                ["\uEFC5", "RAM " + SysStats.ramPct + "%", SysStats.ramPct >= 90, 17, ["foot", "bash", "-ic", "btop"]],
                                ["\udb82\udcae", SysStats.gpuAvailable ? "GPU " + SysStats.gpuPct + "%" : "", false, 24, ["steam"]]
                            ]
                            Rectangle {
                                required property var modelData
                                visible: modelData[1] !== ""
                                width: statRow.implicitWidth + 22; height: 36; radius: 2
                                color: statTap.pressed ? Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.3) : "transparent"
                                Row {
                                    id: statRow
                                    anchors.centerIn: parent
                                    spacing: 7
                                    Text { text: modelData[0]; color: modelData[2] ? theme.caution : theme.color4; font.family: theme.fontMono
                                           font.pixelSize: modelData[3]; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: modelData[1]; color: modelData[2] ? theme.caution : theme.foreground; font.family: theme.fontMain
                                           font.pixelSize: 15; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                                }
                                MouseArea {
                                    id: statTap; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; enabled: modelData[4] !== null
                                    onClicked: { root.open = false; Quickshell.execDetached(modelData[4]) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
