#!/usr/bin/python3 -I
"""Umbriel remembers how wide you last made each app's window (started by Umbriel's config).

New windows open full width (default_extent_fraction in ~/.config/umbriel/config.toml). When you resize a
tiled window, or maximize it, and leave it like that for a moment, the app's next window opens that wide:
the width is written as a normal window rule to the file below, which the config includes and Umbriel
reloads by itself. Back to full width = resize it back (its rule goes away). Forget all: delete the file.

Not remembered: floating, fullscreen, scratchpad and stacked windows, other layouts than scrolling, and
the apps in SKIP. Height and position aren't remembered either.
"""
import json
import os
import re
import select
import socket
import sys
import time
import tomllib

RUN = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
SOCK = os.environ.get("UMBRIEL_SOCKET") or f"{RUN}/umbriel-{os.environ.get('WAYLAND_DISPLAY', '')}.sock"
FILE = os.path.expanduser("~/.local/state/umbriel/window-widths.toml")
SETTLE_S = 1.5                  # a width counts once it stayed the same this long (opening, dragging)
SKIP = re.compile(r"^foot")     # terminals always open maximized (rule in config.toml)


def load():
    try:
        with open(FILE, "rb") as f:
            rules = tomllib.load(f).get("window_rule", [])
        return {re.sub(r"\\(.)", r"\1", r["match"]["app_id"][1:-1]): float(r["default_scrolling_extent"]) for r in rules}
    except (OSError, ValueError, KeyError, TypeError):
        return {}


def save(widths):
    out = ["# Written by ~/scripts/umbriel/window-widths.py: how wide each app was last. Delete to forget.\n"]
    for app, frac in sorted(widths.items()):
        pattern = re.sub(r"([][\\.^$*+?(){}|])", r"\\\1", app)
        out.append(f"[[window_rule]]\nmatch.app_id = '^{pattern}$'\ndefault_scrolling_extent = {frac}\n")
    os.makedirs(os.path.dirname(FILE), exist_ok=True)
    with open(FILE + ".new", "w") as f:
        f.write("\n".join(out))
    os.replace(FILE + ".new", FILE)


def widths_now(windows, modes, areas):
    """window id -> (app id, part of the screen's width), for the windows whose width is yours to set"""
    rows = {}
    for w in windows:
        rows[(w["workspace"], w["column"])] = rows.get((w["workspace"], w["column"]), 0) + 1
    out = {}
    for w in windows:
        app, total = w["app_id"], areas.get(w["output"])
        if (not app or not total or w["w"] <= 0 or w["column"] < 0 or w["floating"] or w["fullscreen"] or w["scratchpad"]
                or w["minimized"] or rows[(w["workspace"], w["column"])] > 1 or modes.get(w["workspace"]) != "scrolling"
                or SKIP.search(app) or "'" in app or not app.isprintable()):
            continue
        full = w["maximized"] or w["maximized_to_edges"]
        frac = 1.0 if full else round((w["w"] + 2) / total, 2)      # + 2: the borders
        out[w["id"]] = (app, 1.0 if frac >= 0.98 else max(0.1, frac))
    return out


def main():
    s = socket.socket(socket.AF_UNIX)
    s.connect(SOCK)
    s.sendall(json.dumps({"cmd": "subscribe", "events": ["workspaces", "windows", "outputs"]}).encode() + b"\n")
    windows, modes, areas, buf = [], {}, {}, b""
    seen = {}       # window id -> [width, since when, settled width or None]
    while True:
        waiting = any(v[0] != v[2] for v in seen.values())
        if select.select([s], [], [], 0.3 if waiting else None)[0]:
            data = s.recv(1 << 16)
            if not data:
                return                      # Umbriel ended
            *lines, buf = (buf + data).split(b"\n")
            for line in filter(None, lines):
                ev = json.loads(line)
                kind, d = ev.get("event"), ev.get("data")
                if kind == "windows":
                    windows = d
                elif kind == "workspaces":
                    modes = {w["id"]: w["layout"] for w in d}
                elif kind == "outputs":
                    areas = {o["name"]: o["usable_area"]["width"] for o in d}
        now, cur = time.monotonic(), widths_now(windows, modes, areas)
        seen = {i: v for i, v in seen.items() if i in cur}
        for i, (app, frac) in cur.items():
            v = seen.setdefault(i, [frac, now, None])
            if v[0] != frac:
                v[0], v[1] = frac, now
            elif v[2] != frac and now - v[1] >= SETTLE_S:
                first, v[2] = v[2] is None, frac
                known = load()
                if first or known.get(app, 1.0) == frac:
                    continue                # the width it opened with, or nothing new
                known.pop(app, None)
                if frac < 1.0:
                    known[app] = frac
                save(known)


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, ConnectionError, FileNotFoundError) as e:
        sys.exit(f"window-widths: {e}")
