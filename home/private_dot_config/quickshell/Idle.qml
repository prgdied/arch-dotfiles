import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Idle handling (replaces hypridle). Same steps as before:
//   4:30 dim the backlight (laptop; no-op on desktop monitors) + keyboard backlight off
//   5:00 lock (Lock.qml)        7:00 screens off        12:00 suspend (laptops only)
// "Activity" = keyboard / mouse / touch (niri's idle notification) OR a controller: padd.py prints
// "active" (throttled) and Controller.qml calls padActivity(), so a game played on a pad doesn't
// lock, and a game left alone still locks on top of it (focus loss pauses many games).
// Stay-awake requests are all respected: apps via niri (org.freedesktop.ScreenSaver / Wayland
// idle-inhibit → IdleMonitor.respectInhibitors) and logind idle inhibitors (Caffeine, Sunshine:
// `systemd-inhibit --what=idle`, read from logind's BlockInhibited).
// Also locks before suspend / lid close (logind PrepareForSleep, holding a delay inhibitor until
// the lock is up) and on `loginctl lock-session`.
//   qs ipc call idle status
Scope {
    id: root
    required property var lock          // Lock.qml

    readonly property int dimAfter:  270
    readonly property int lockAfter: 300
    readonly property int offAfter:  420
    // laptops only (anything with a battery): suspend 5 min after the screens went off.
    // Respects the same stay-awake requests (Caffeine, video playing, controller) as the steps above.
    readonly property int suspendAfter: 720
    property bool hasBattery: false
    Process {
        running: true
        command: ["sh", "-c", "ls /sys/class/power_supply/ | grep -q '^BAT'"]
        onExited: function(code) { root.hasBattery = code === 0 }
    }

    // ── Controller activity ─────────────────────────────────────────────────
    property real lastPad: 0
    property real now: Date.now()
    function padActivity() {
        lastPad = Date.now()
        _tick()
    }
    function _padIdle(sec) { return now - lastPad >= sec * 1000 }

    // ── logind idle inhibitors (Caffeine, Sunshine) ─────────────────────────
    property bool sysInhibit: false
    property bool inhibitKnown: false   // steps wait for the first answer after going idle
    Process {
        id: inhibitQuery
        command: ["gdbus", "call", "--system", "--dest", "org.freedesktop.login1",
                  "--object-path", "/org/freedesktop/login1", "--method",
                  "org.freedesktop.DBus.Properties.Get", "org.freedesktop.login1.Manager", "BlockInhibited"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.sysInhibit = text.split(/[^a-z-]+/).indexOf("idle") !== -1
                root.inhibitKnown = true
            }
        }
    }

    // Re-checked every 5 s while any step's keyboard/mouse timer has run out, so a recent
    // controller press or an inhibitor still holds that step back.
    readonly property bool anyIdle: dimMon.isIdle || lockMon.isIdle || offMon.isIdle || sleepMon.isIdle
                                  || lockedOffMon.isIdle || lockedSleepMon.isIdle
    function _tick() {
        now = Date.now()
        if (anyIdle && !inhibitQuery.running) inhibitQuery.running = true
    }
    onAnyIdleChanged: { if (!anyIdle) { sysInhibit = false; inhibitKnown = false } _tick() }
    Timer { interval: 5000; repeat: true; running: root.anyIdle; onTriggered: root._tick() }

    IdleMonitor { id: dimMon;  timeout: root.dimAfter;  respectInhibitors: true }
    IdleMonitor { id: lockMon; timeout: root.lockAfter; respectInhibitors: true }
    IdleMonitor { id: offMon;  timeout: root.offAfter;  respectInhibitors: true }
    IdleMonitor { id: sleepMon; timeout: root.suspendAfter; respectInhibitors: true; enabled: root.hasBattery }

    readonly property bool _free: inhibitKnown && !sysInhibit
    readonly property bool dimmed:     dimMon.isIdle  && _free && _padIdle(dimAfter)
    readonly property bool lockDue:    lockMon.isIdle && _free && _padIdle(lockAfter)
    readonly property bool screensOff: offMon.isIdle  && _free && _padIdle(offAfter)
    readonly property bool sleepDue:   hasBattery && sleepMon.isIdle && _free && _padIdle(suspendAfter)
    onSleepDueChanged: if (sleepDue) { console.warn("idle: suspending (idle", suspendAfter, "s)"); _sh("systemctl suspend") }

    // ── Locked laptop: you're away, so stay-awake requests no longer count ──────
    // Caffeine / video keep an UNLOCKED screen on. Once locked (Super+Shift+L, Super+Shift+P, idle
    // lock), a laptop turns its screens off 1 min after the last input and suspends 5 min after
    // that, whatever is inhibiting. Desktop unchanged: Sunshine streams need its (dummy) screen on.
    readonly property bool awayMode: hasBattery && lock.locked
    readonly property int lockedOffAfter: 60
    readonly property int lockedSleepAfter: 360
    IdleMonitor { id: lockedOffMon;   timeout: root.lockedOffAfter;   respectInhibitors: false; enabled: root.awayMode }
    IdleMonitor { id: lockedSleepMon; timeout: root.lockedSleepAfter; respectInhibitors: false; enabled: root.awayMode }
    readonly property bool lockedScreensOff: awayMode && lockedOffMon.isIdle && _padIdle(lockedOffAfter)
    readonly property bool lockedSleepDue:   awayMode && lockedSleepMon.isIdle && _padIdle(lockedSleepAfter)
    onLockedSleepDueChanged: if (lockedSleepDue) {
        console.warn("idle: suspending (locked,", lockedSleepAfter, "s without input)")
        _sh("systemctl suspend")
    }
    // Super+Shift+P: lock and turn the screens off now (laptop then suspends 5 min later)
    function turnScreensOff() {
        lock.lock()
        _sh("niri msg action power-off-monitors")
    }

    function _sh(cmd) { Quickshell.execDetached(["sh", "-c", cmd]) }
    onDimmedChanged: dimmed
        ? _sh("brightnessctl -s --class=backlight set 10; brightnessctl -sd '*::kbd_backlight' set 0")
        : _sh("brightnessctl -r --class=backlight; brightnessctl -rd '*::kbd_backlight'")
    onLockDueChanged: if (lockDue) lock.lock()
    readonly property bool anyScreensOff: screensOff || lockedScreensOff
    onAnyScreensOffChanged: anyScreensOff
        ? _sh("niri msg action power-off-monitors")
        : _sh("niri msg action power-on-monitors; brightnessctl -r --class=backlight")

    // ── logind: sleep + lock-session ────────────────────────────────────────
    property string sessionPath: ""
    Process {
        running: true
        command: ["sh", "-c", "gdbus call --system --dest org.freedesktop.login1 --object-path /org/freedesktop/login1 "
            + "--method org.freedesktop.login1.Manager.GetSession \"${XDG_SESSION_ID:-$(loginctl show-user \"$USER\" -p Display --value)}\""]
        stdout: StdioCollector {
            onStreamFinished: { var m = /'([^']+)'/.exec(text); root.sessionPath = m ? m[1] : "" }
        }
    }
    Process {
        id: logindWatch
        running: true
        // stdbuf: gdbus's stdout is block-buffered into a pipe, so signals would arrive late
        command: ["stdbuf", "-oL", "gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1"]
        stdout: SplitParser {
            onRead: function(line) {
                if (line.indexOf(".Manager.PrepareForSleep (true") !== -1) root._beforeSleep()
                else if (line.indexOf(".Manager.PrepareForSleep (false") !== -1) root._afterSleep()
                else if (root.sessionPath !== "" && line.indexOf(root.sessionPath + ": org.freedesktop.login1.Session.Lock ") === 0)
                    root.lock.lock()
            }
        }
        onRunningChanged: if (!running) watchRestart.restart()
    }
    Timer { id: watchRestart; interval: 5000; onTriggered: logindWatch.running = true }

    // Delay inhibitor: logind waits (up to InhibitDelayMaxSec, 5 s) for it before suspending.
    // `cat` keeps it open; closing its stdin releases it cleanly (no stray child process).
    Process {
        id: sleepDelay
        running: true
        stdinEnabled: true
        command: ["systemd-inhibit", "--what=sleep", "--mode=delay", "--who=quickshell",
                  "--why=Lock the screen before sleep", "cat"]
        onRunningChanged: if (!running && !root.suspending) delayRestart.restart()
    }
    Timer { id: delayRestart; interval: 2000; onTriggered: { sleepDelay.stdinEnabled = true; sleepDelay.running = true } }

    property bool suspending: false
    function _beforeSleep() {
        suspending = true
        console.warn("idle: PrepareForSleep at", Date.now() % 100000, "inhibit pid", sleepDelay.processId)
        // Watchdog outside QML: on the laptop the in-QML release below never happened (logind
        // waited the full 5 s on every suspend, 2026-12-16), so a shell ends `cat` after 2 s
        // whatever QML is doing. pkill -P: only the cat under OUR systemd-inhibit.
        if (sleepDelay.processId > 0)
            _sh("sleep 2; pkill -x -P " + sleepDelay.processId + " cat")
        releaseWhenLocked.restart()
        lock.lock()
    }
    // release as soon as the lock is really on screen (secure), or after 1.5 s whatever happens
    property real _sleepAsked: 0
    Timer {
        id: releaseWhenLocked
        interval: 50; repeat: true
        onRunningChanged: if (running) root._sleepAsked = Date.now()
        onTriggered: {
            if (root.lock.secure || Date.now() - root._sleepAsked > 1500) {
                stop()
                console.warn("idle: releasing sleep delay at", Date.now() % 100000, "secure", root.lock.secure)
                Qt.callLater(function() { sleepDelay.stdinEnabled = false })   // EOF → cat exits → released
            }
        }
    }
    function _afterSleep() {
        suspending = false
        _sh("niri msg action power-on-monitors")
        if (!sleepDelay.running) { sleepDelay.stdinEnabled = true; sleepDelay.running = true }
        if (hasBattery) lidRecheck.restart()
    }
    // A laptop that wakes by itself in a bag (12-15: woke 3 s after suspending, stayed up 2 h) gets
    // no new "lid closed" event, so logind never suspends it again. 20 s after any wake: lid still
    // closed and no external screen → back to sleep.
    Timer {
        id: lidRecheck
        interval: 20000
        onTriggered: root._sh("grep -qs closed /proc/acpi/button/lid/*/state"
            + " && [ \"$(niri msg outputs | grep -c '^Output')\" -le 1 ]"
            + " && { echo 'idle: lid still closed after wake, suspending again' >&2; systemctl suspend; }")
    }

    IpcHandler {
        target: "idle"
        function screensOff(): void { root.turnScreensOff() }
        function status(): string {
            var padAgo = root.lastPad ? Math.round((Date.now() - root.lastPad) / 1000) + " s ago" : "never"
            return "idle(dim/lock/off): " + dimMon.isIdle + "/" + lockMon.isIdle + "/" + offMon.isIdle
                + ", controller: " + padAgo + ", logind idle inhibitor: " + root.sysInhibit
                + ", dimmed: " + root.dimmed + ", screens off: " + root.screensOff
                + ", away mode (locked laptop): " + root.awayMode + ", locked screens off: " + root.lockedScreensOff
                + ", suspend at " + root.suspendAfter + " s: " + (root.hasBattery ? root.sleepDue : "off (no battery)")
                + ", sleep delay held: " + sleepDelay.running + ", session: " + (root.sessionPath || "?")
        }
    }
}
