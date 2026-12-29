pragma Singleton
import QtQuick
import Quickshell

// Which panels and right-click menus are open, on every screen together. The click catchers in shell.qml
// (one per screen) show while anything is open anywhere, so a click on ANY monitor closes it; before, an
// open panel kept the keyboard while you clicked into a window on another monitor.
Singleton {
    id: root
    property var open: ({})          // key ("panel:DP-1", "tray:DP-1", "vpn:DP-1" ...) -> screen name
    readonly property bool any: Object.keys(open).length > 0
    // everything except what `keep` names closes itself
    signal closeAll(string keep)

    function set(key, screenName, isOpen) {
        if (isOpen === (open[key] !== undefined)) return
        const o = Object.assign({}, open)
        if (isOpen) o[key] = screenName
        else delete o[key]
        open = o
        if (isOpen) closeAll(key)    // only one open at a time, across all monitors
    }
    function onScreen(name) { return Object.values(open).indexOf(name) >= 0 }
}
