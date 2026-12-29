import QtQuick
import Quickshell.Io

Item {
    id: root
    implicitWidth:  netText.implicitWidth
    implicitHeight: 26

    signal toggleMenu()

    // Status comes from the shared NetStatus singleton
    readonly property bool   _online:   NetStatus.online
    readonly property bool   _wifi:     NetStatus.wifi
    readonly property int    _strength: NetStatus.strength
    readonly property string _ssid:     NetStatus.ssid

    property string _wifiIcon: {
        var s = _strength
        if (s <= 0) return "\uDB82\uDD2F" // MDI: wifi-strength-outline
        if (s < 25) return "\uDB82\uDD1F" // MDI: wifi-strength-1
        if (s < 50) return "\uDB82\uDD22" // MDI: wifi-strength-2
        if (s < 75) return "\uDB82\uDD25" // MDI: wifi-strength-3
        return             "\uDB82\uDD28" // MDI: wifi-strength-4 (Full)
    }

    Text {
        id: netText
        anchors.centerIn: parent
        leftPadding: 4; rightPadding: 4
        text: {
            if (!root._online) return "\uEAD0"       // MDI: lan-disconnect
            if (root._wifi)    return root._wifiIcon
            return             "\uDB80\uDE00"        // MDI: ethernet
        }
        font.family:    theme.fontMono
        font.pixelSize: 15
        color:          root._online ? theme.color4 : theme.caution
        verticalAlignment: Text.AlignVCenter
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggleMenu()
    }

    // ── Hover text: network, signal, and the speed right now ────────────────
    HoverHandler {
        id: hover
        onHoveredChanged: root._showTip()
    }
    function _showTip() {
        tooltipBridge.show(root, hover.hovered,
            !root._online ? ["Disconnected"] :
            (root._wifi ? [root._ssid || "WiFi", "Signal: " + root._strength + "%"] : ["Ethernet"])
                .concat(["↓ " + root._rateText(root._down), "↑ " + root._rateText(root._up)]))
    }

    // Bytes per second (-1 = not measured yet), read only while hovering. Counted on the real network
    // cards (Ethernet, Wi-Fi, USB, mobile) only: VPN and Docker traffic goes through them too and would
    // count twice.
    property real _down: -1
    property real _up:   -1
    property var  _prev: null           // { t, rx, tx } from the last reading

    function _rateText(b) {
        if (b < 0)          return "…"
        if (b < 1000)       return Math.round(b) + " B/s"
        if (b < 999500)     return Math.round(b / 1000) + " KB/s"
        if (b < 99950000)   return (b / 1e6).toFixed(1) + " MB/s"
        return Math.round(b / 1e6) + " MB/s"
    }
    function _sample() {
        netDev.reload()
        var rx = 0, tx = 0, now = Date.now()
        netDev.text().split("\n").forEach(function(l) {
            var m = /^\s*((?:en|eth|wl|ww|usb)[^:]*):\s*(.*)$/.exec(l)
            if (!m) return
            var n = m[2].trim().split(/\s+/).map(Number)
            rx += n[0]; tx += n[8]
        })
        var p = _prev
        // a counter that went down = a card was unplugged or restarted: skip that reading
        if (p && now > p.t && rx >= p.rx && tx >= p.tx) {
            _down = (rx - p.rx) * 1000 / (now - p.t)
            _up   = (tx - p.tx) * 1000 / (now - p.t)
            _showTip()
        }
        _prev = { t: now, rx: rx, tx: tx }
    }
    FileView { id: netDev; path: "/proc/net/dev"; blockLoading: true; printErrors: false }
    Timer {
        interval: root._down < 0 ? 400 : 1000      // first number quickly, then once a second
        repeat: true; triggeredOnStart: true
        running: hover.hovered && root._online
        onRunningChanged: if (!running) { root._prev = null; root._down = -1; root._up = -1 }
        onTriggered: root._sample()
    }
}
