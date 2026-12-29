#!/usr/bin/env python3
"""Virtual input helper for the quickshell on-screen keyboard (and, later, controller + mouse mode).

Runs as a child of quickshell (Keyboard.qml), one command per line on stdin:
    key KEY_A [KEY_LEFTCTRL KEY_LEFTMETA ...]   press the key with these modifiers held, release all
    down KEY_X / up KEY_X                       hold / release a single key
Also prints "esc" when Esc is pressed on a physical keyboard (not this virtual one), so the
on-screen keyboard can close; it only looks for Esc and never grabs, so the key still reaches apps.
It types through a uinput virtual keyboard: a real kernel input device, so niri treats it like
any keyboard (Super shortcuts included). Needs write access to /dev/uinput (the "input" group or
the uaccess rule that Steam/Sunshine install).
"""
import select
import sys
import threading
import time

try:
    from evdev import InputDevice, UInput, ecodes as e, list_devices
except ImportError:
    print("error python-evdev missing", flush=True)
    sys.exit(1)

KEYS = [v for k, v in e.ecodes.items() if k.startswith("KEY_") and isinstance(v, int) and v < 0x2ff]
try:
    ui = UInput({e.EV_KEY: sorted(set(KEYS))}, name="quickshell virtual keyboard")
except Exception as err:  # no permission on /dev/uinput
    print(f"error {err}", flush=True)
    sys.exit(1)
time.sleep(0.2)  # let the compositor pick the device up
print("ready", flush=True)


out_lock = threading.Lock()


def say(msg):
    with out_lock:
        print(msg, flush=True)


def watch_esc():
    """Physical keyboards (anything with Esc + letter keys, not quickshell's own): Esc -> "esc"."""
    devs, last_scan = {}, 0.0
    while True:
        now = time.monotonic()
        if now - last_scan > 3:                   # keyboards plugged in / Sunshine's appearing
            last_scan = now
            present = set(list_devices())
            # forget paths that are gone: Sunshine's virtual devices come and go every session and
            # eventN numbers get reused, so a path once "not a keyboard" can be a keyboard later
            for path in [p for p in devs if p not in present]:
                d = devs.pop(path)
                if d is not None:
                    try:
                        d.close()
                    except OSError:
                        pass
            for path in present:
                if path in devs:
                    continue
                try:
                    d = InputDevice(path)
                    keys = d.capabilities().get(e.EV_KEY, [])
                    if d.name.startswith("quickshell") or e.KEY_ESC not in keys or e.KEY_A not in keys:
                        d.close()
                        devs[path] = None     # not a keyboard: don't reopen it every scan
                        continue
                    devs[path] = d
                except OSError:
                    pass
        live = {d.fd: (p, d) for p, d in devs.items() if d is not None}
        try:
            r, _, _ = select.select(list(live), [], [], 1.0)
        except (OSError, ValueError):
            r = []
        for fd in r:
            path, d = live[fd]
            try:
                for ev in d.read():
                    if ev.type == e.EV_KEY and ev.code == e.KEY_ESC and ev.value == 1:
                        say("esc")
            except OSError:                       # unplugged
                devs.pop(path, None)
                try:
                    d.close()
                except OSError:
                    pass


threading.Thread(target=watch_esc, daemon=True).start()


def code(name):
    c = e.ecodes.get(name)
    return c if isinstance(c, int) else None


# How long a tapped key stays down. Games look at the keyboard once per frame, so a press and release in the
# same instant is easily missed; F keys (game / mod menus) stay down longer than normal typing.
HOLD, HOLD_F = 0.02, 0.08
F_KEYS = {e.ecodes[f"KEY_F{n}"] for n in range(1, 25)}


def emit(c, val):
    ui.write(e.EV_KEY, c, val)
    ui.syn()


for line in sys.stdin:
    parts = line.split()
    if not parts:
        continue
    cmd, args = parts[0], [code(a) for a in parts[1:]]
    if None in args:
        continue
    try:
        if cmd == "key" and args:
            key, mods = args[0], args[1:]
            for m in mods:
                emit(m, 1)
            emit(key, 1)
            time.sleep(HOLD_F if key in F_KEYS else HOLD)
            emit(key, 0)
            for m in reversed(mods):
                emit(m, 0)
        elif cmd == "down" and args:
            emit(args[0], 1)
        elif cmd == "up" and args:
            emit(args[0], 0)
    except OSError as err:
        say(f"error {err}")
ui.close()
