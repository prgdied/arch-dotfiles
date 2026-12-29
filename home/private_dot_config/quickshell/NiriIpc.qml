import QtQuick
import Quickshell.Io

// Workspaces + the focused window, from niri's event stream (`niri msg -j event-stream`: the full
// lists first, then every change as it happens). Was polling: `niri msg workspaces` every 200 ms and
// bash + niri + a python3 start every 300 ms for the window title (~8 processes a second, forever).
// Same properties as before: workspaces (niri's workspace objects), focusedWindowTitle, focusedAppId.
Item {
    id: root

    property var    workspaces:         []
    property string focusedWindowTitle: ""
    property string focusedAppId:       ""  // for window icon lookup

    property var _windows: ({})             // id -> window object
    property var _focusedId: null
    property int windowsRev: 0              // bumped on every window change (bindings re-read activeWindowOn)

    // the active window of the workspace shown on OUTPUT (null: none)
    function activeWindowOn(output) {
        const ws = workspaces.find(w => w.output === output && w.is_active)
        return ws && ws.active_window_id != null ? (_windows[ws.active_window_id] || null) : null
    }

    function _updateFocused() {
        const w = _focusedId !== null ? _windows[_focusedId] : null
        focusedWindowTitle = w ? (w.title || "") : ""
        focusedAppId       = w ? (w.app_id || "") : ""
    }
    // copy so bindings on `workspaces` see a new value
    function _patchWorkspaces(fn) {
        const list = workspaces.map(w => Object.assign({}, w))
        list.forEach(fn)
        workspaces = list
    }

    function _event(ev) {
        if (ev.WorkspacesChanged) {
            workspaces = ev.WorkspacesChanged.workspaces
        } else if (ev.WorkspaceActivated) {
            const id = ev.WorkspaceActivated.id, focused = ev.WorkspaceActivated.focused
            const out = (workspaces.find(w => w.id === id) || {}).output
            _patchWorkspaces(w => {
                if (w.id === id) { w.is_active = true; if (focused) w.is_focused = true }
                else {
                    if (w.output === out) w.is_active = false
                    if (focused) w.is_focused = false
                }
            })
        } else if (ev.WorkspaceActiveWindowChanged) {
            const e = ev.WorkspaceActiveWindowChanged
            _patchWorkspaces(w => { if (w.id === e.workspace_id) w.active_window_id = e.active_window_id })
        } else if (ev.WorkspaceUrgencyChanged) {
            const e = ev.WorkspaceUrgencyChanged
            _patchWorkspaces(w => { if (w.id === e.id) w.is_urgent = e.urgent })
        } else if (ev.WindowsChanged) {
            const m = {}
            let f = null
            for (const w of ev.WindowsChanged.windows) { m[w.id] = w; if (w.is_focused) f = w.id }
            _windows = m; _focusedId = f; _updateFocused(); windowsRev++
        } else if (ev.WindowOpenedOrChanged) {
            const w = ev.WindowOpenedOrChanged.window
            _windows[w.id] = w
            if (w.is_focused) _focusedId = w.id
            if (w.id === _focusedId) _updateFocused()
            windowsRev++
        } else if (ev.WindowClosed) {
            delete _windows[ev.WindowClosed.id]
            if (ev.WindowClosed.id === _focusedId) { _focusedId = null; _updateFocused() }
            windowsRev++
        } else if (ev.WindowLayoutsChanged) {   // sizes / positions (fullscreen, resizes)
            for (const c of ev.WindowLayoutsChanged.changes)
                if (_windows[c[0]]) _windows[c[0]].layout = c[1]
            windowsRev++
        } else if (ev.WindowFocusChanged) {
            _focusedId = ev.WindowFocusChanged.id
            _updateFocused()
        }
    }

    Process {
        id: stream
        running: true
        command: ["niri", "msg", "-j", "event-stream"]
        stdout: SplitParser {
            onRead: function(line) {
                let ev
                try { ev = JSON.parse(line) } catch (e) { return }
                root._event(ev)
            }
        }
        // niri restarted / socket not ready yet: reconnect (the stream resends everything)
        onRunningChanged: if (!running) reconnect.restart()
    }
    Timer { id: reconnect; interval: 1000; onTriggered: stream.running = true }
}
