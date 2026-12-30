import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

// Session lock. ext-session-lock: if quickshell dies while locked, niri keeps the screen
// locked (red). Recover: Ctrl+Alt+F2 (or SSH in), log in, then start quickshell again and take
// the lock over + unlock it:
//   export WAYLAND_DISPLAY=wayland-1; setsid -f quickshell; sleep 2
//   qs ipc call lock lock; qs ipc call lock unlock
// then Ctrl+Alt+F1 (or whichever VT niri is on).
//
//   quickshell ipc call lock lock      lock now
//   quickshell ipc call lock preview   10 s non-locking preview on the first screen
//
// Password goes through /etc/pam.d/login (same stack hyprlock used). Where
// pam_fprintd is installed (laptop) a second PAM context using ./pam/fprint
// runs in parallel, so either a finger or the password unlocks.
Scope {
    id: root

    property bool   locked:    false
    property bool   previewing: false
    property string buffer:    ""          // typed password, shared by all screens
    property string state:     ""          // "" | "checking" | "fail" | "fp" (fingerprint matched)
    // wrong password: rofi "Lock Screen Image" > Message writes ~/.config/lock-screen/message
    readonly property string failText: (_msg.loaded && _msg.text().trim()) || "denied"
    property string fpMessage: ""
    property bool   fpAvailable: false
    property int    lockoutLeft: 0         // seconds until pam_faillock accepts the password again (0 = not locked out)
    // shown under the password box
    readonly property string message: lockoutLeft > 0
        ? "Locked out: too many wrong passwords. Try again in " + Math.ceil(lockoutLeft / 60) + " min"
          + (fpAvailable ? ", or use your fingerprint" : "")
        : fpMessage
    readonly property bool secure: sessionLock.secure   // the lock is really on screen (Idle.qml: before sleep)

    // lock background: what rofi "Lock Screen Image" wrote to ~/.config/lock-screen/image: a picture's path, "black" (new
    // installs start with it) or "wallpaper". No such file: the niri overview backdrop picked in skwd-wall
    // (niri.backdrop in ~/.config/skwd-wall-v2/config.json); falls back to the
    // current wallpaper (pywal) when there is none or it follows the wallpaper.
    // Read fresh every time the screen locks: skwd rewrites its config by replacing the file,
    // and a file watcher can lose track of it and keep a stale copy (lock showed the wallpaper).
    // reload() finishes after it returns: text() right after it still had the previous contents, so a
    // lock showed whatever the config said at the lock before. _choose() runs again when the reads land.
    property string wallpaper: ""
    function _pickWallpaper() {
        _skwd.reload(); _wal.reload(); _set.reload(); _msg.reload()
        _choose()
    }
    function _choose() {
        var img = "", set = _set.loaded ? _set.text().trim() : ""
        if (set === "black")     { wallpaper = ""; return }
        if (set === "wallpaper") { wallpaper = _wal.text().trim(); return }
        if (set !== "")          { wallpaper = set; return }     // picture deleted: black
        try {
            var n = JSON.parse(_skwd.text()).niri || {}
            if (!n.backdropFollowWallpaper) img = n.backdrop || ""   // overviewBackdrop not checked: backdrop.sh shows it either way
        } catch (e) {}
        wallpaper = img !== "" ? img : _wal.text().trim()
    }

    // ── Controller (Controller.qml): while the lock is up it drives only the lock screen ──
    readonly property bool active: locked || previewing
    property int  pads: 0              // controllers connected
    property string padY: "Y"          // the Y button's label on the controller in use (△ on PlayStation)
    property bool padKeys: false       // the keyboard on padScreen is open (LockSurface sets it)
    signal padNav(string dir)
    signal padButton(string b)
    readonly property string padScreen: {     // the focused screen
        const ws = niriIpc.workspaces || [], names = Quickshell.screens.map(s => s.name)
        for (let i = 0; i < ws.length; i++) if (ws[i].is_focused && names.includes(ws[i].output)) return ws[i].output
        return names[0] || ""
    }

    function lock() {
        if (locked) return
        _pickWallpaper()
        buffer = ""; state = ""; fpMessage = ""
        locked = true
        lockoutCheck.running = true
    }

    // Login lock (autologin): lock.sh leaves this file while it waits for quickshell, so the screen
    // locks while the config loads, before the bar shows. lock.sh still checks, and locks if this didn't.
    FileView {
        id: _atStart
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/lock-at-start"
        blockLoading: true
        printErrors: false
    }
    Component.onCompleted: { _atStart.waitForJob(); if (_atStart.loaded) lock() }

    function submit() {
        if (state === "checking" || buffer === "") return
        state = "checking"
        if (!pam.active) pam.start()
        else if (pam.responseRequired) pam.respond(buffer)
    }

    // With autologin nothing unlocks GNOME Keyring at login, so apps later pop up "unlock
    // your login keyring". After a correct password here, hand it to the keyring (via
    // stdin; it is not kept anywhere).
    property string _keyringPw: ""
    function _unlockKeyring() {
        if (keyringUnlock.running) return
        _keyringPw = buffer
        keyringUnlock.running = true
    }
    Process {
        id: keyringUnlock
        // keyring-unlock.py unlocks the RUNNING daemon (Seahorse's UnlockWithMasterPassword over a
        // Secret Service session). "gnome-keyring-daemon --unlock" only started a second daemon
        // ("another secret service is running") and left the real keyring locked.
        // No fallback to "gnome-keyring-daemon --unlock" (see above). Run through sh so the process
        // always starts (and onExited always clears the password): a missing helper = exit 127, logged.
        command: ["sh", "-c", "exec \"$HOME/scripts/keyring-unlock.py\""]
        stdinEnabled: true
        onStarted: { write(root._keyringPw); root._keyringPw = ""; stdinEnabled = false }
        onExited: function(code) { root._keyringPw = ""; stdinEnabled = true; if (code !== 0) console.warn("lock: keyring unlock exited", code) }
    }

    function _unlocked() {
        if (pam.active) pam.abort()
        if (fp.active)  fp.abort()
        buffer = ""; state = ""; fpMessage = ""
        locked = false
    }

    FileView {
        id: _wal
        blockLoading: true
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root._choose()
        path: Quickshell.env("HOME") + "/.cache/wal/wal"
        printErrors: false
    }

    FileView {
        id: _msg
        blockLoading: true
        watchChanges: true
        onFileChanged: reload()
        path: Quickshell.env("HOME") + "/.config/lock-screen/message"
        printErrors: false
    }

    FileView {
        id: _set
        blockLoading: true
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root._choose()
        path: Quickshell.env("HOME") + "/.config/lock-screen/image"
        printErrors: false
    }

    FileView {
        id: _skwd
        blockLoading: true
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root._choose()
        path: Quickshell.env("HOME") + "/.config/skwd-wall-v2/config.json"
        printErrors: false
    }

    // ── Password ────────────────────────────────────────────────────────────
    PamContext {
        id: pam
        config: "login"
        onPamMessage: if (messageIsError) root.fpMessage = message
        onResponseRequiredChanged: {
            if (!responseRequired) return
            respond(root.buffer)
        }
        onCompleted: function(result) {
            if (result === PamResult.Success) { root._unlockKeyring(); root._unlocked(); return }
            root.buffer = ""
            root.state = "fail"
            failReset.restart()
            lockoutCheck.running = true
        }
        onError: function(err) {
            console.warn("lock: PAM error", PamError.toString(err))
            root.buffer = ""
            root.state = "fail"
            failReset.restart()
        }
    }
    // After 3 wrong passwords pam_faillock refuses even the right one for 10 min (faillock.conf: deny,
    // unlock_time), which looked just like a wrong password. Prints the seconds left, or 0.
    Process {
        id: lockoutCheck
        command: ["bash", "-c", `
            conf() { sed -nE "s/^ *$1 *= *([0-9]+).*/\\1/p" /etc/security/faillock.conf 2>/dev/null | tail -1; }
            deny=$(conf deny); wait=$(conf unlock_time); n=0; last=0
            while read -r day time _; do
                t=$(date -d "$day $time" +%s) || continue
                n=$((n + 1)); (( t > last )) && last=$t
            done < <(LC_ALL=C faillock --user "$(id -un)" 2>/dev/null | grep -E '^[0-9]{4}-.* V *$')
            left=$((last + \${wait:-600} - $(date +%s)))
            (( n >= \${deny:-3} && left > 0 )) && echo $left || echo 0`]
        stdout: StdioCollector { onStreamFinished: root.lockoutLeft = parseInt(text) || 0 }
    }
    Timer { interval: 5000; repeat: true; running: root.lockoutLeft > 0; onTriggered: lockoutCheck.running = true }
    Timer { id: failReset; interval: 2500; onTriggered: if (root.state === "fail") root.state = "" }

    // ── Fingerprint (only where pam_fprintd exists) ─────────────────────────
    Process {
        running: true
        command: ["test", "-e", "/usr/lib/security/pam_fprintd.so"]
        onExited: function(code) { root.fpAvailable = (code === 0) }
    }
    PamContext {
        id: fp
        configDirectory: Quickshell.shellDir + "/pam"
        config: "fprint"
        // no on-screen fingerprint prompts ("Place your finger..."); the box animates on a match
        onCompleted: function(result) {
            if (result === PamResult.Success) { root.state = "fp"; fpUnlock.restart(); return }
            fpRetry.restart()       // timed out / too many tries: listen again
        }
        onError: function(err) { console.warn("lock: fprint PAM error", PamError.toString(err)); fpRetry.restart() }
    }
    // let the box fill with dots before the lock goes away (LockSurface animates state "fp")
    Timer { id: fpUnlock; interval: 1000; onTriggered: root._unlocked() }
    Timer { id: fpRetry; interval: 1500; onTriggered: if (root.locked && !fp.active) fp.start() }
    onLockedChanged: if (locked && fpAvailable && !fp.active) fp.start()

    // ── The lock itself ─────────────────────────────────────────────────────
    WlSessionLock {
        id: sessionLock
        locked: root.locked
        WlSessionLockSurface {
            id: lockSurf
            color: "black"
            LockSurface { anchors.fill: parent; ctx: root; screenName: lockSurf.screen ? lockSurf.screen.name : "" }
        }
    }

    // Non-locking preview (for screenshots / tweaking the look)
    PanelWindow {
        visible: root.previewing
        screen: Quickshell.screens[0]
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell-lock-preview"
        color: "black"
        LockSurface { anchors.fill: parent; ctx: root; preview: true; screenName: root.padScreen }
    }
    Timer { id: previewEnd; interval: 10000; onTriggered: root.previewing = false }

    IpcHandler {
        target: "lock"
        function lock(): void    { root.lock() }
        function preview(): void { root._pickWallpaper(); lockoutCheck.running = true; root.previewing = true; previewEnd.restart() }
        function image(): string  { root._pickWallpaper(); return root.wallpaper }   // which picture the lock uses
        function isLocked(): bool { return root.locked }
        // Rescue from another login of the same user (e.g. SSH when there's no keyboard and touch
        // broke): `qs ipc call lock unlock`. The IPC socket is only reachable as this user, who could
        // already do the same by other means.
        function unlock(): void  { if (root.locked) root._unlocked() }
    }
}
