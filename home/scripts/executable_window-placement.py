#!/usr/bin/env python3
"""niri window placement helper (spawned at startup by niri's config).

1. Follow the launch: niri opens every new window on the focused monitor. When an
   app shows a loading/splash window and then its real window (Discord), and you
   moved to another monitor meanwhile, the real window lands on the wrong one.
   Here a new window goes to the workspace of the same app's window that opened
   in the last FOLLOW_S seconds or closed in the last CLOSED_S, and focus stays
   where you are. "Same app" = same process for native Wayland apps, same app-id
   for X11 ones (they all share xwayland-satellite's pid).
   Downside: opening a 2nd window of a single-process app (Firefox) on purpose on
   another monitor within FOLLOW_S of its first one sends it to the first one.

2. Apps started from rofi open on the workspace rofi was used on, wherever you are by the
   time their window appears. rofi-launcher.sh writes that monitor + workspace to
   $XDG_RUNTIME_DIR/rofi-launch and the processes rofi started to rofi-launch.cmd; windows
   of those processes or their children go there, also a splash and the real window after it
   (Discord: three), as long as they come within FOLLOW_S of each other. Focus stays where
   you are when a window had to be moved.

3. Steam (X11 via xwayland-satellite) sometimes names its friends list / toasts
   only after the window maps, which niri's open-time rules miss:
     - "Friends List"                 -> floating, centered
     - "notificationtoasts_N_desktop" -> floating, bottom-right, focus handed back
"""
import json
import os
import re
import subprocess
import sys
import time
import traceback

FOLLOW_S = 20        # how recent the app's other (still open) window must be
CLOSED_S = 10        # a closed window (splash) only counts this long after closing
LAUNCH_S = 60        # an app started from rofi may take this long to show its window
APPID_WAIT_S = 5     # a window may get its app-id a moment after it opens
TOAST = re.compile(r"^notificationtoasts_\d+_desktop$")
MARGIN = 12          # same gap as the toast window rule
BAR = 26             # quickshell bottom bar (Theme.qml barHeightFor, non-touch)


def act(*args):
    subprocess.run(["niri", "msg", "action", *args], check=False,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def niri_json(what):
    out = subprocess.run(["niri", "msg", "-j", what], capture_output=True, text=True)
    return json.loads(out.stdout) if out.returncode == 0 else None


def comm(pid):
    try:
        with open(f"/proc/{pid}/comm") as f:
            return f.read().strip()
    except OSError:
        return ""


def environ(pid, name):
    try:
        with open(f"/proc/{pid}/environ", "rb") as f:
            for v in f.read().split(b"\0"):
                if v.startswith(name.encode() + b"="):
                    return v.split(b"=", 1)[1].decode(errors="replace")
    except OSError:
        pass
    return None


def parents(pid):
    """pid, its parent, grandparent ..."""
    pid = str(pid)
    for _ in range(12):
        if pid in ("0", "1", ""):
            return
        yield pid
        try:
            with open(f"/proc/{pid}/stat") as f:
                pid = f.read().rsplit(")", 1)[1].split()[1]
        except (OSError, IndexError):
            return


def rofi_launch():
    """The last launch from rofi, if recent: (id, monitor, workspace id, process numbers, program names)."""
    path = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "rofi-launch")
    try:
        if time.time() - os.stat(path).st_mtime > LAUNCH_S:
            return None
        with open(path) as f:
            lid, output, ws = (f.read().splitlines() + [""])[:3]
    except (OSError, ValueError):
        return None
    pids, names = set(), set()
    try:
        with open(path + ".cmd") as f:
            lines = f.read().splitlines()
        if lines and lines[0] == lid:
            pids = set(lines[1].split())
            names = {n for w in lines[2:] for n in (w, re.sub(r"(-stable|-bin|-desktop|\.sh)$", "", w))}
    except (OSError, IndexError):
        pass
    return lid, output, int(ws) if ws.isdigit() else None, pids, names


class Placer:
    def __init__(self):
        self.windows = {}      # id -> latest window json (open windows)
        self.hist = {}         # id -> {app, pid, ws, output, idx, opened, closed}
        self.workspaces = {}   # id -> workspace json
        self.pending = {}      # new window id -> open time (follow not decided yet)
        self.steam_done = set()
        self.focus_hist = []   # recently focused window ids, newest last
        self.launch = (None, 0.0)   # last rofi launch that got a window, and when its latest one opened

    # ── helpers ──────────────────────────────────────────────────────────
    def record(self, w, opened=None):
        ws = self.workspaces.get(w.get("workspace_id")) or {}
        h = self.hist.setdefault(w["id"], {"opened": opened or 0.0, "closed": None})
        h.update(app=w.get("app_id") or "", pid=w.get("pid"),
                 ws=w.get("workspace_id"), output=ws.get("output"), idx=ws.get("idx"))

    def is_toast(self, w):
        return w.get("app_id") == "steam" and bool(TOAST.match(w.get("title") or ""))

    def prev_focus(self, exclude):
        for wid in reversed(self.focus_hist):
            if wid != exclude and wid in self.windows:
                return wid
        return None

    # ── 1. follow the launch ─────────────────────────────────────────────
    def follow(self, w):
        wid, app, pid = w["id"], w.get("app_id") or "", w.get("pid")
        if self.is_toast(w):
            return
        shared_pid = pid and comm(pid) in ("xwayland-satell", "Xwayland")
        now = time.monotonic()
        ref, ref_t = None, 0.0
        for rid, h in self.hist.items():
            if rid == wid:
                continue
            # native Wayland apps: the same running process (splash and main window share it; a
            # closed earlier instance or a 2nd terminal don't). X11 apps all report
            # xwayland-satellite's pid, so for them the app-id is all there is.
            same = (app and h["app"] == app) if shared_pid else (pid and h["pid"] == pid)
            if not same:
                continue
            closed = h["closed"] is not None
            t = h["closed"] if closed else h["opened"]
            if now - t <= (CLOSED_S if closed else FOLLOW_S) and t > ref_t:
                ref, ref_t = h, t
        if not ref or ref["ws"] == w.get("workspace_id") or ref["output"] is None:
            return

        here = self.workspaces.get(w.get("workspace_id")) or {}
        # the reference workspace may be gone (niri drops empty workspaces): same
        # monitor, same position is the next best thing
        target = self.workspaces.get(ref["ws"])
        output = target["output"] if target else ref["output"]
        idx = target["idx"] if target else ref["idx"]
        back_to = self.prev_focus(wid)
        if output != here.get("output"):
            act("move-window-to-monitor", "--id", str(wid), output)
        act("move-window-to-workspace", "--window-id", str(wid), "--focus", "false", str(idx))
        # note where it went right away: a sibling window opening in the same instant (GIMP's
        # main window + welcome dialog) may pick this one as its reference before niri reports the move
        self.hist[wid].update(ws=target["id"] if target else ref["ws"], output=output, idx=idx)
        focused = next((x["id"] for x in niri_json("windows") or [] if x["is_focused"]), None)
        if focused == wid and back_to is not None:
            act("focus-window", "--id", str(back_to))

    # ── 2. apps started from rofi ────────────────────────────────────────
    def from_rofi(self, w):
        """True when this window belongs to the last rofi launch (it is on rofi's workspace then)."""
        launch = rofi_launch()
        if not launch or self.is_toast(w):
            return False
        lid, output, ws_id, pids, names = launch
        now = time.monotonic()
        if self.launch[0] == lid and now - self.launch[1] > FOLLOW_S:
            return False                 # its windows are up: a later one is yours
        pid, app = w.get("pid"), (w.get("app_id") or "").lower()
        mine = pid and (environ(pid, "ROFI_LAUNCH") == lid or any(p in pids for p in parents(pid)))
        if not mine and self.launch[0] != lid:      # an app that was already running: by name, first window only
            mine = bool(names & {app, app.rsplit(".", 1)[-1], comm(pid).lower() if pid else ""} - {""})
        if not mine:
            return False
        self.launch = (lid, now)
        here = self.workspaces.get(w.get("workspace_id"))
        spaces = [x for x in self.workspaces.values() if x["output"] == output]
        if not here or not spaces:
            return True                  # a scratchpad window, or that monitor is gone
        there = self.workspaces.get(ws_id)
        if not there or there["output"] != output:
            # an empty workspace is dropped when you leave it: the empty one at the end is the same thing
            there = max(spaces, key=lambda x: x["idx"])
        if here["id"] == there["id"]:
            return True
        back_to = self.prev_focus(w["id"])
        if here["output"] != output:
            act("move-window-to-monitor", "--id", str(w["id"]), output)
        act("move-window-to-workspace", "--window-id", str(w["id"]), "--focus", "false", str(there["idx"]))
        self.hist[w["id"]].update(ws=there["id"], output=output, idx=there["idx"])
        focused = next((x["id"] for x in niri_json("windows") or [] if x["is_focused"]), None)
        if focused == w["id"] and back_to is not None:
            act("focus-window", "--id", str(back_to))
        return True

    # ── 3. Steam late titles ─────────────────────────────────────────────
    def steam(self, w):
        wid, title = w["id"], w.get("title") or ""
        if w.get("app_id") != "steam" or wid in self.steam_done:
            return
        lay = w.get("layout") or {}
        if title == "Friends List":
            self.steam_done.add(wid)
            if not w["is_floating"]:
                act("toggle-window-floating", "--id", str(wid))
            act("center-window", "--id", str(wid))
        elif TOAST.match(title):
            self.steam_done.add(wid)
            if not w["is_floating"]:
                act("toggle-window-floating", "--id", str(wid))
                time.sleep(0.15)   # let it resize to its floating size, then re-read
                lay = next((x["layout"] for x in niri_json("windows") or [] if x["id"] == wid), lay)
            ws = self.workspaces.get(w.get("workspace_id")) or {}
            out = (niri_json("outputs") or {}).get(ws.get("output")) or {}
            size = out.get("logical")
            tw, th = lay.get("tile_size") or (0, 0)
            if size:
                x = int(size["width"] - tw - MARGIN)
                y = int(size["height"] - th - MARGIN - BAR)
                pos = lay.get("tile_pos_in_workspace_view")
                if not pos or abs(pos[0] - x) > 40 or abs(pos[1] - y) > 40:
                    act("move-floating-window", "--id", str(wid), "-x", str(x), "-y", str(y))
            back_to = self.prev_focus(wid)
            if w["is_focused"] and back_to is not None:
                act("focus-window", "--id", str(back_to))

    # ── event loop ───────────────────────────────────────────────────────
    def run(self):
        proc = subprocess.Popen(["niri", "msg", "-j", "event-stream"],
                                stdout=subprocess.PIPE, text=True)
        for line in proc.stdout:
            try:
                ev = json.loads(line)
            except ValueError:
                continue
            # one odd event (unexpected JSON, a niri IPC hiccup) must not end the helper: niri starts it
            # once per login, so a crash would silently stop placement until the next login
            try:
                self.handle(ev)
            except Exception:
                traceback.print_exc(file=sys.stderr)

    def handle(self, ev):
        now = time.monotonic()

        if "WorkspacesChanged" in ev:
            self.workspaces = {x["id"]: x for x in ev["WorkspacesChanged"]["workspaces"]}
        elif "WindowsChanged" in ev:          # initial state: existing windows are old
            self.windows = {x["id"]: x for x in ev["WindowsChanged"]["windows"]}
            for x in self.windows.values():
                self.record(x)
                if x["is_focused"]:
                    self.focus_hist.append(x["id"])
                if x.get("app_id") == "steam":
                    self.steam_done.add(x["id"])
        elif "WindowFocusChanged" in ev:
            wid = ev["WindowFocusChanged"]["id"]
            w = self.windows.get(wid)
            if wid is not None and not (w and self.is_toast(w)):
                self.focus_hist = [i for i in self.focus_hist if i != wid][-30:] + [wid]
        elif "WindowClosed" in ev:
            wid = ev["WindowClosed"]["id"]
            self.windows.pop(wid, None)
            self.pending.pop(wid, None)
            self.steam_done.discard(wid)
            if wid in self.hist:
                self.hist[wid]["closed"] = now
            for k in [k for k, h in self.hist.items()
                      if h["closed"] is not None and now - h["closed"] > FOLLOW_S]:
                del self.hist[k]
        elif "WindowOpenedOrChanged" in ev:
            w = ev["WindowOpenedOrChanged"]["window"]
            wid = w["id"]
            if wid not in self.windows:       # newly opened
                self.pending[wid] = now
                self.record(w, opened=now)
            else:
                self.record(w)
            self.windows[wid] = w
            if wid in self.pending:
                if w.get("app_id"):
                    del self.pending[wid]
                    if not self.from_rofi(w):
                        self.follow(w)
                elif now - self.pending[wid] > APPID_WAIT_S:
                    del self.pending[wid]
            self.steam(w)


if __name__ == "__main__":
    Placer().run()
