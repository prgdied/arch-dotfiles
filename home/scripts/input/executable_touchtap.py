#!/usr/bin/env python3
"""Multi-finger taps on a touchscreen (lisgd only does swipes). Started by touch-mode.sh next to lisgd.
    touchtap.py /dev/input/eventN [FINGERS]   (default 3; touch-mode.sh passes TAP_FINGERS)
3-finger tap (all three down together, lifted within 0.4 s, barely moved) -> toggle the on-screen
keyboard. Reads only; doesn't grab, so lisgd and apps still get every touch.
"""
import os
import subprocess
import sys
import time

from evdev import InputDevice, ecodes as e

FINGERS = int(sys.argv[2]) if len(sys.argv) > 2 else 3
MAX_TIME = 0.4          # seconds from the first finger down to the last finger up
MAX_MOVE = 0.03         # fraction of the screen a finger may move

dev = InputDevice(sys.argv[1])
rng = {c: dev.absinfo(c) for c in (e.ABS_MT_POSITION_X, e.ABS_MT_POSITION_Y)}
span = {c: (i.max - i.min) or 1 for c, i in rng.items()}

slot = 0
last = {}               # slot -> [x, y]: the kernel only sends changed values, so a new touch at the
                        # same spot as the slot's previous one comes without a position
active = {}             # slot -> [start x, start y] (filled in at the end of the touch-down frame)
peak = 0
t0 = None
moved = False
touched = False

for ev in dev.read_loop():
    if ev.type == e.EV_SYN and ev.code == e.SYN_REPORT:
        for sl, start in active.items():
            if start is None:
                active[sl] = list(last.get(sl, [None, None]))
        continue
    if ev.type != e.EV_ABS:
        continue
    if ev.code == e.ABS_MT_SLOT:
        slot = ev.value
    elif ev.code == e.ABS_MT_TRACKING_ID:
        if ev.value >= 0:
            if not touched:     # first touch: the ☰ handle may show now (HANDLE=auto, virtual touchscreens)
                touched = True
                subprocess.Popen([os.path.expanduser("~/scripts/touch-mode.sh"), "touched"],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if not active:
                t0, peak, moved = time.monotonic(), 0, False
            active[slot] = None
            peak = max(peak, len(active))
        else:
            active.pop(slot, None)
            if not active and t0 is not None:
                if peak == FINGERS and not moved and time.monotonic() - t0 <= MAX_TIME:
                    subprocess.Popen(["qs", "ipc", "call", "osk", "toggle"],
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                t0 = None
    elif ev.code in (e.ABS_MT_POSITION_X, e.ABS_MT_POSITION_Y):
        i = 0 if ev.code == e.ABS_MT_POSITION_X else 1
        last.setdefault(slot, [None, None])[i] = ev.value
        start = active.get(slot)
        if start and start[i] is not None and abs(ev.value - start[i]) > MAX_MOVE * span[ev.code]:
            moved = True
