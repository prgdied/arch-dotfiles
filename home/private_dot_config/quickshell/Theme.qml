import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    property color background:  "#1e1e2e"
    property color foreground:  "#cdd6f4"
    property color color1:      "#cba6f7"
    property color color4:      "#89b4fa"
    property color color5:      "#f38ba8"
    property color color13:     "#cba6f7"
    property color color15:     "#a6e3a1"
    property color caution:     "#fab387"
    property color warning:     "#f9e2af"
    property color misc:        "#94e2d5"

    property string fontMain:   "Monocraft"   // follows the System Font script (fontFile below)
    property string fontMono:   "JetBrains Mono Nerd Font"
    property int    fontSize:   11
    property int    fontSizePx: 15

    // Touch mode (TouchSheet.qml) draws the bar bigger on its outputs; panels use barHeightFor()
    // to sit right above it. Everything else keeps its normal size.
    property string touchOutput:   ""   // comma-separated output names (touch-mode.sh SCREENS)
    readonly property var touchOutputs: touchOutput.split(",").filter(n => n !== "")
    function isTouch(name) { return touchOutputs.indexOf(name) >= 0 }
    // where touch mode opens things: the focused screen if it's a touch-mode screen, else the first one
    function touchPick(focused) { return touchOutputs.length === 0 || isTouch(focused) ? focused : touchOutputs[0] }
    property real   touchBarScale: 1.5
    property string touchBarWidgets: "auto"   // auto | hide | show (touch-mode.sh BAR_WIDGETS)
    // portrait screen (a phone streaming in portrait): bigger still, for thumbs
    // (BAR_SCALE_PORTRAIT in ~/.config/touch-mode/config, touch-mode.sh options -> v; default 2.2)
    readonly property real portraitBarScale: {
        const m = touchConf.text().match(/^BAR_SCALE_PORTRAIT=([0-9.]+)\s*$/m)
        const v = m ? parseFloat(m[1]) : 0
        return v >= 1 && v <= 4 ? v : 2.2
    }
    FileView {
        id: touchConf
        path: Quickshell.env("HOME") + "/.config/touch-mode/config"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    // portrait: BAR_SCALE_PORTRAIT is in screen pixels, so divide by the output scale
    // (OUTPUT_SCALE_PORTRAIT 2 would otherwise double it again)
    function barScaleFor(scr)  {
        if (scr && scr.height > scr.width)
            return Math.max(portraitBarScale, isTouch(scr.name) ? touchBarScale : 1) / Math.max(1, scr.devicePixelRatio || 1)
        return (scr && isTouch(scr.name)) ? touchBarScale : 1
    }
    function barHeightFor(scr) { return Math.round(26 * barScaleFor(scr)) }

    FileView {
        id: fontFile
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/fontconfig/conf.d/62-desktop-font.conf"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const m = text().match(/<edit name="family"[^>]*><string>([^<]+)<\/string>/)
            if (m) root.fontMain = m[1].replace(/&amp;/g, "&")
        }
    }

    FileView {
        id: walFile
        path: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/wal/colors.json"
        watchChanges: true
        onFileChanged: walFile.reload()
        onLoaded: root._parseWal(walFile.text())
    }

    function _parseWal(text) {
        try {
            var data = JSON.parse(text)
            var c = data.colors
            var s = data.special
            if (!c || !s) return
            if (s.background) root.background = s.background
            if (s.foreground) root.foreground  = s.foreground
            if (c.color1)     root.color1      = c.color1
            if (c.color4)     root.color4      = c.color4
            if (c.color5)     root.color5      = c.color5
            if (c.color13)    root.color13     = c.color13
            if (c.color15)    root.color15     = c.color15
            if (c.color9)     root.caution     = c.color9
            if (c.color3)     root.warning     = c.color3
            if (c.color6)     root.misc        = c.color6
        } catch(e) {
            console.warn("Theme: parse error:", e)
        }
    }
}
