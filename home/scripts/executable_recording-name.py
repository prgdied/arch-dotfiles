#!/usr/bin/env python3
"""Free file name for a new recording: "<window> <date>.mp4", then "(1)", "(2)" ... if taken.

  recording-name.py DIR [OUTPUT]     prints the full path (the file is not created)
                                     OUTPUT: a name (DP-1) or a slurp geometry ("2460,0 2560x1440")

<window> is the active window on OUTPUT (the monitor being recorded), or the focused window when
OUTPUT is empty/unknown, or "Desktop" when that monitor shows no window. The title is cleaned up
for a file name: browser suffixes ("— Mozilla Firefox") and characters that file names or
terminals don't like are dropped, and it is cut to about 50 characters at a word boundary.
Used by: rofi "Screen Recorder", controller-record.py.
"""
import json, os, re, subprocess, sys
from datetime import datetime

DATE = "%d-%m-%y"      # same as the Screen Recorder's old names (10-12-26.mp4)
MAX = 50

def niri(what):
    try:
        r = subprocess.run(["niri", "msg", "--json", what], capture_output=True, text=True, timeout=3)
        return json.loads(r.stdout)
    except Exception:
        return None

def output_at(geom):
    """slurp "x,y wxh" -> the output whose logical area starts there"""
    m = re.match(r"^(-?\d+),(-?\d+) ", geom)
    if not m:
        return geom
    x, y = int(m[1]), int(m[2])
    for name, o in (niri("outputs") or {}).items():
        lg = o.get("logical") or {}
        if (lg.get("x"), lg.get("y")) == (x, y):
            return name
    return ""

def window(output):
    output = output_at(output) if output else ""
    win = None
    if output:
        wins = {w["id"]: w for w in niri("windows") or []}
        for ws in niri("workspaces") or []:
            if ws.get("output") == output and ws.get("is_active"):
                win = wins.get(ws.get("active_window_id"))
                if win is None:
                    return ""                       # that monitor shows only the wallpaper
                break
    if win is None:
        win = niri("focused-window")
    if not win:
        return ""
    return win.get("title") or win.get("app_id") or ""

def clean(title):
    t = re.sub(r"\s+[—–-]\s+(Mozilla Firefox|Firefox|Chromium|Google Chrome|Brave)$", "", title)
    t = re.sub(r"\s+[—–]\s+[^—–]+ profile$", "", t)     # Firefox with several profiles
    t = re.sub(r"[^\w\s.,'&!()#+-]", " ", t)          # / \ : * ? " < > | emoji, symbols
    t = re.sub(r"\s+", " ", t).strip(" .-")
    if len(t) > MAX:
        cut = t[:MAX].rsplit(" ", 1)[0]
        t = (cut if len(cut) > MAX // 2 else t[:MAX]).rstrip(" .,-")
    return t

def main():
    if len(sys.argv) < 2:
        sys.exit("usage: recording-name.py DIR [OUTPUT]")
    folder, output = sys.argv[1], (sys.argv[2] if len(sys.argv) > 2 else "")
    base = (clean(window(output)) or "Desktop") + " " + datetime.now().strftime(DATE)
    path, n = os.path.join(folder, base + ".mp4"), 0
    while os.path.exists(path):
        n += 1
        path = os.path.join(folder, f"{base} ({n}).mp4")
    print(path)

if __name__ == "__main__":
    main()
