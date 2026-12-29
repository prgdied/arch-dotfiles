#!/usr/bin/env python3
"""Turn the built-in screen the way the device is held. Started by touch-mode.sh while touch mode is on.
    autorotate.py OUTPUT STATE_DIR
Reads the accelerometer through iio-sensor-proxy (its monitor-sensor program). No sensor: ends by itself.
Works in niri and Umbriel (`niri msg output ... transform`; scripts/umbriel/bin/niri translates it).

STATE_DIR/rotate-base holds the output and the rotation it had before ("eDP-1 normal"): that one counts as
upright, so panels that need a fixed rotation in the config stay right, and touch-mode.sh off goes back to it.
Touch follows the screen in both compositors; swipes (lisgd) don't, so STATE_DIR/wake tells touch-mode.sh to
restart them for the new direction.
"""
import json
import os
import re
import select
import subprocess
import sys
import time

SETTLE = 0.6            # seconds a position has to last: picking the device up shouldn't spin the screen
NO_SENSOR = 60          # seconds to wait for a sensor that shows up late (login right after boot)
TURNS = {"normal": 0, "left-up": 90, "bottom-up": 180, "right-up": 270}   # edge that is up -> transform

out, state = sys.argv[1], sys.argv[2]
base_file = os.path.join(state, "rotate-base")


def log(msg):
    print(time.strftime("%H:%M:%S"), msg, flush=True)


def transform():
    r = subprocess.run(["niri", "msg", "--json", "outputs"], capture_output=True, text=True)
    o = json.loads(r.stdout or "{}").get(out) or {}
    return ((o.get("logical") or {}).get("transform") or "").lower()      # "" = screen off


def rotated(base, turn):
    """"flipped-90" turned by 90 -> "flipped-180"."""
    flip = "flipped" in base
    deg = (int((re.search(r"\d+", base) or [0])[0]) + turn) % 360
    return "-".join(x for x in ("flipped" if flip else "", str(deg) if deg else "") if x) or "normal"


def turn_to(position):
    want = rotated(base, TURNS[position])
    if transform().replace("flipped", "").strip("-") == want.replace("flipped", "").strip("-"):
        return True
    r = subprocess.run(["niri", "msg", "output", out, "transform", want], capture_output=True, text=True)
    log(f"{position} -> {want}" + (f": {r.stderr.strip()}" if r.returncode else ""))
    if r.returncode:
        return False
    try:                                    # nobody listening (gestures off): fine
        fd = os.open(os.path.join(state, "wake"), os.O_WRONLY | os.O_NONBLOCK)
        os.write(fd, b"\n")
        os.close(fd)
    except OSError:
        pass
    return True


try:
    base = open(base_file).read().split()[1]
except (OSError, IndexError):
    base = rotated(transform(), 0)
    with open(base_file, "w") as f:
        f.write(f"{out} {base}\n")

try:
    sensor = subprocess.Popen(["monitor-sensor", "--accel"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
except OSError:
    sys.exit("monitor-sensor is missing (package iio-sensor-proxy)")

fd, buf, found, last = sensor.stdout.fileno(), b"", False, ""
pending, due = None, None
start = time.monotonic()
while True:
    now = time.monotonic()
    if not found and now - start > NO_SENSOR:
        log("no accelerometer")
        sensor.kill()
        break
    wait = None if found else max(0.1, start + NO_SENSOR - now + 0.1)
    if due is not None:
        wait = max(0, due - now)
    if select.select([fd], [], [], wait)[0]:
        data = os.read(fd, 4096)
        if not data:
            log(f"monitor-sensor ended: {last}")          # e.g. polkit: only the active login session may read it
            break
        *lines, buf = (buf + data).split(b"\n")
        for line in lines:
            line = line.decode(errors="replace")
            last = line.strip() or last
            if "Has accelerometer" in line or "Accelerometer appeared" in line:
                found = True
                log(line.strip())
            m = re.search(r"orientation(?: changed)?: ([a-z-]+)", line)
            if m:                           # "undefined" (lying flat): stay as it is
                pending = m[1] if m[1] in TURNS else None
                due = time.monotonic() + SETTLE if pending else None
    elif due is not None and time.monotonic() >= due:
        due = None if turn_to(pending) else time.monotonic() + 5
