import QtQuick
import Quickshell
import Quickshell.Io

// Controller support: runs ~/scripts/input/padd.py and connects it to the action sheet, the
// on-screen keyboard and mouse mode. Settings (touch-mode.sh options, ~/.config/touch-mode/config):
//   PAD_SHEET=select|start|guide|off   hold it to open the action sheet (default select)
//   PAD_MOUSE=start|select|guide|off   hold it for mouse mode on/off (default start)
//   PAD_AUTOSTART=on                   touch mode on while a controller is connected
// Both off = the helper doesn't run at all.
//   qs ipc call pad setMouse on|off|toggle    qs ipc call pad info
Scope {
    id: root
    property int pads: 0
    // button labels of the controller in use ("kind" from padd): Xbox letters or PlayStation shapes
    property string kind: "xbox"
    readonly property var sonyNames: ({ A: "✕", B: "○", X: "□", Y: "△", LB: "L1", RB: "R1", LT: "L2", RT: "R2",
                                        Start: "Options", Select: "Create" })
    function label(name) { return kind === "sony" ? (sonyNames[name] || name) : name }   // label("Y")
    function relabel(text) {        // Xbox names in a sentence ("Hold Select", "LT / RT") -> this pad's
        return kind === "sony" ? String(text).replace(/\b(A|B|X|Y|LB|RB|LT|RT|Start|Select)\b/g, m => sonyNames[m]) : text
    }
    property bool mouse: false

    FileView {
        id: conf
        path: Quickshell.env("HOME") + "/.config/touch-mode/config"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    function setting(key, def) {
        const m = conf.text().match(new RegExp("^" + key + "=(\\S+)", "m"))
        return m ? m[1] : def
    }
    readonly property string sheetKey: setting("PAD_SHEET", "select")
    readonly property string mouseKey: setting("PAD_MOUSE", "start")
    readonly property string hybrid: setting("PAD_HYBRID", "on")   // off: menus take the whole pad in mouse mode
    onHybridChanged: sendCfg()
    readonly property bool enabled: sheetKey !== "off" || mouseKey !== "off"
    onSheetKeyChanged: sendCfg()
    onMouseKeyChanged: sendCfg()
    function sendCfg() { if (helper.running) helper.write("cfg sheet=" + sheetKey + " mouse=" + mouseKey + " hybrid=" + hybrid + "\n") }

    // what the controller drives right now; the helper grabs the pads while this isn't "none"
    // While locked the lock screen gets it ("lock": Y opens its keyboard, "osk": that keyboard is open), so
    // games and mouse-mode shortcuts (launcher, workspaces) do nothing behind the lock.
    readonly property string ui: lockScreen.active ? (lockScreen.padKeys ? "osk" : "lock")
                               : touchSheet.open ? "sheet" : osk.shown ? "osk" : "none"
    onUiChanged: if (helper.running) helper.write("ui " + ui + "\n")

    Binding { target: lockScreen; property: "pads"; value: root.pads }
    Binding { target: lockScreen; property: "padY"; value: root.label("Y") }

    Process {
        id: helper
        running: root.enabled
        command: ["python3", Quickshell.env("HOME") + "/scripts/input/padd.py"]
        stdinEnabled: true
        onRunningChanged: if (!running) { root.mouse = false; root.pads = 0 }
        stdout: SplitParser {
            onRead: function(line) {
                const w = line.split(" ")
                switch (w[0]) {
                case "ready":
                    root.sendCfg(); helper.write("ui " + root.ui + "\n"); break
                case "pads": {
                    const n = parseInt(w[1]), was = root.pads
                    root.pads = n
                    if (was === 0 && n > 0) Quickshell.execDetached(["sh", "-c", "\"$HOME/scripts/touch-mode.sh\" auto pad on"])
                    if (was > 0 && n === 0) Quickshell.execDetached(["sh", "-c", "\"$HOME/scripts/touch-mode.sh\" auto pad off"])
                    break
                }
                case "kind":
                    root.kind = w[1]; break
                case "super":   // LB held on the controller = Super: the keyboard shows it pressed
                    osk.padSuper = w[1] === "1"
                    break
                case "hold":
                    if (w[1] === "sheet" && !lockScreen.active) touchSheet.padOpen()
                    break
                case "mouse":
                    root.mouse = w[1] === "on"
                    // button summary from binds.py (☰ → Controls has the full list)
                    OsdState.show(root.mouse ? "Mouse mode on" : "Mouse mode off", "󰍽", -1,
                                  root.mouse ? (touchSheet.binds.osd || "L stick move · R stick scroll") + " · all: ☰ → Controls"
                                             : "hold " + root.mouseKey + " to turn it back on")
                    touchSheet.refreshBinds()
                    break
                case "act":     // a mouse-mode button bound to the keyboard / the action sheet
                    if (lockScreen.active) break
                    if (w[1] === "keyboard") { osk.byPad = true; osk.shown = !osk.shown }
                    else if (w[1] === "sheet") touchSheet.padOpen()
                    break
                case "nav":
                    if (lockScreen.active) lockScreen.padNav(w[1])
                    else if (root.ui === "sheet") touchSheet.padNav(w[1])
                    else if (root.ui === "osk") osk.padNav(w[1])
                    break
                case "btn":
                    if (lockScreen.active) lockScreen.padButton(w[1])
                    else if (root.ui === "sheet") touchSheet.padButton(w[1])
                    else if (root.ui === "osk") osk.padButton(w[1])
                    break
                case "active":                  // any controller input: counts against idle (Idle.qml)
                    idle.padActivity()
                    break
                case "error":
                    console.warn("padd:", line)
                    break
                }
            }
        }
    }

    IpcHandler {
        target: "pad"
        function setMouse(state: string): void { if (helper.running) helper.write("mouse " + state + "\n") }
        function info(): string {
            return (helper.running ? "running" : "off") + ", " + root.pads + " controller(s), mouse " + (root.mouse ? "on" : "off")
                 + ", sheet=" + root.sheetKey + " mouse=" + root.mouseKey + ", ui " + root.ui
        }
    }
}
