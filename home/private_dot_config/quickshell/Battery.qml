import QtQuick
import Quickshell.Io

Item {
    id: root
    // Always fixed width so the button is always present
    implicitWidth:  ico.implicitWidth
    implicitHeight: 26
    visible:        true

    property bool hasBattery: false

    Process {
        id: batDetect
        command: ["bash", "-c", "ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1"]
        running: true
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) { root.batDir = line.trim(); root.hasBattery = root.batDir !== "" }
        }
    }

    property int  pct:        100
    property bool charging:   false
    property string timeLeft: ""
    property string status:   ""        // the kernel's word: Charging, Discharging, Full, Not charging
    property real   watts:    0         // going in or out right now
    property int    health:   0         // capacity today vs. when new, in % (0 = unknown)
    signal openPowerMenu()

    property bool isWarning:  pct <= 25 && !charging
    property bool isCritical: pct <= 10 && !charging

    // Opacity blink logic only runs if a battery is actually present
    property bool _blinkState: false
    Timer {
        interval: root.isCritical ? 67 : 500
        running:  root.isWarning && root.hasBattery
        repeat:   true
        onTriggered: root._blinkState = !root._blinkState
    }
    onIsWarningChanged: if (!isWarning) _blinkState = false

    property color _iconColor: theme.color4
    property real  _iconOpacity: (root.isWarning && root._blinkState) ? 0.0 : 1.0

    // ── Notifications (Only run if hasBattery) ────────────────────────────────
    property int _lastNotifiedThreshold: 100
    onPctChanged: {
        if (!root.hasBattery || root.charging) return
        if      (root.pct <= 5  && root._lastNotifiedThreshold > 5)
            { root._lastNotifiedThreshold = 5; notifProc.send(5)  }
        else if (root.pct <= 10 && root._lastNotifiedThreshold > 10)
            { root._lastNotifiedThreshold = 10; notifProc.send(10) }
        else if (root.pct <= 15 && root._lastNotifiedThreshold > 15)
            { root._lastNotifiedThreshold = 15; notifProc.send(15) }
    }
    onChargingChanged: {
        if (root.charging) {
            root._lastNotifiedThreshold = 100
            // Plugged in: the low battery warnings are done, on screen and in the center
            notifState.dismissMany(notifState.list.filter(function(x) { return x.appName === "Battery" })
                                                  .map(function(x) { return x.id }))
        }
        // Time estimate flips between "to full" and "to empty"; refresh it
        if (root.hasBattery) { timeProc.running = false; timeProc.running = true }
    }

    Process {
        id: notifProc
        function send(level) {
            var urgency = (level <= 10) ? "critical" : "normal"
            var body    = (level <= 5)  ? "Plug in immediately." : "Connect your charger."
            command = ["notify-send", "--urgency=" + urgency, "--icon=battery-low",
                       "--app-name=Battery", "Battery at " + level + "%", body]
            running = false; running = true
        }
    }

    // ── Icon Handling ─────────────────────────────────────────────────────────
    readonly property var _icons: [
        "\udb80\udc8e","\udb80\udc7b","\udb80\udc7b","\udb80\udc7e","\udb80\udc7e",
        "\udb80\udc81","\udb80\udc81","\udb80\udc81","\udb80\udc79","\udb80\udc79","\udb80\udc79"
    ]

    property string _icon: {
        if (!hasBattery) return "\u23fb" // Power icon for Desktop
        if (charging) return "\udb80\udc84"
        return _icons[Math.min(Math.floor(pct / 10), 10)]
    }

    // ── Data Polling ──────────────────────────────────────────────────────────
    // Fast: capacity + status straight from sysfs (cheap, updates instantly on unplug)
    // capacity + status read in-process every 2 s (was a bash + 2x cat + 2x head each time)
    property string batDir: ""
    FileView { id: capFile;    path: root.batDir !== "" ? root.batDir + "/capacity" : ""; blockLoading: true; printErrors: false }
    FileView { id: statusFile; path: root.batDir !== "" ? root.batDir + "/status" : "";   blockLoading: true; printErrors: false }
    // Watts and health: some batteries report energy (uWh/uW), others charge and current (uAh/uA)
    function _bat(f) { return root.batDir !== "" ? root.batDir + "/" + f : "" }
    FileView { id: powFile;  path: root._bat("power_now");          blockLoading: true; printErrors: false }
    FileView { id: curFile;  path: root._bat("current_now");        blockLoading: true; printErrors: false }
    FileView { id: voltFile; path: root._bat("voltage_now");        blockLoading: true; printErrors: false }
    FileView { id: eFull;    path: root._bat("energy_full");        blockLoading: true; printErrors: false }
    FileView { id: eNew;     path: root._bat("energy_full_design"); blockLoading: true; printErrors: false }
    FileView { id: cFull;    path: root._bat("charge_full");        blockLoading: true; printErrors: false }
    FileView { id: cNew;     path: root._bat("charge_full_design"); blockLoading: true; printErrors: false }
    function _num(fv) { fv.reload(); return Math.abs(parseInt(fv.text())) }   // NaN when the file isn't there
    function _samplePower() {
        var w = _num(powFile) / 1e6
        if (isNaN(w)) w = _num(curFile) * _num(voltFile) / 1e12
        root.watts = isNaN(w) ? 0 : w
        var h = _num(eFull) / _num(eNew)
        if (isNaN(h)) h = _num(cFull) / _num(cNew)
        root.health = isFinite(h) ? Math.round(h * 100) : 0
    }
    Timer {
        interval: 2000; running: root.hasBattery; repeat: true; triggeredOnStart: true
        onTriggered: {
            capFile.reload(); statusFile.reload()
            root.pct = parseInt(capFile.text().trim()) || 100
            const st = statusFile.text().trim()
            root.status = st
            if (batTip.hovered) root._samplePower()
            root.charging = st === "Charging" || st === "Full"
        }
    }

    // Slow: upower time estimate (spawns several processes, so poll it rarely)
    Timer {
        interval: 30000; running: root.hasBattery; repeat: true; triggeredOnStart: true
        onTriggered: { timeProc.running = false; timeProc.running = true }
    }

    Process {
        id: timeProc
        command: ["bash", "-c",
            "upower -i $(upower -e | grep BAT | head -1) 2>/dev/null | " +
            "awk '/time to/{print $(NF-1)\" \"$NF}'"]
        stdout: StdioCollector {
            onStreamFinished: root.timeLeft = text.trim()
        }
    }

    Text {
        id: ico
        anchors.centerIn: parent
        leftPadding: 8
        rightPadding: 0
        text:           root._icon

        // Grouped property block removes parser ambiguity completely
        font {
            family: theme.fontMono
            pixelSize: root.hasBattery ? 17 : 14
        }

        color:          root._iconColor
        opacity:        root._iconOpacity
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }

    TapHandler { onTapped: root.openPowerMenu() }

    LiveTip {
        id: batTip
        onHoveredChanged: if (hovered && root.hasBattery) root._samplePower()
        cursorShape: Qt.PointingHandCursor
        lines: {
            if (!root.hasBattery) return ["Power Menu"]
            var l = [
                root.pct + "% \u2014 " + (root.status === "Full" || root.pct >= 100 ? "Full" :
                    root.status === "Not charging" ? "Plugged in" : root.charging ? "Charging" : "On battery")
            ]
            if (root.watts >= 0.1) l.push((root.charging ? "Charging with " : "Using ") + root.watts.toFixed(1) + " W")
            if (root.timeLeft) l.push(root.timeLeft + " remaining")
            if (root.health > 0) l.push("Health: " + root.health + "%")
            if (root.isWarning)  l.push("Low battery")
            if (root.isCritical) l.push("Critical!")
            return l
        }
    }
}
