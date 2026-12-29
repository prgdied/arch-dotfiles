#!/usr/bin/env python3
"""Controller recording: one controller button starts / stops a screen recording.

    controller-record.py on | off | toggle | status   the feature (a systemd user service; stays on
                                                      across reboots until turned off)
    controller-record.py learn                        press the button to use (saved to the config)
    controller-record.py run                          the watcher itself (what the service runs)

A recording is the focused screen (niri) with desktop sound, encoded on the graphics card (wf-recorder
+ VAAPI, so games keep their frame rate), saved to ~/Videos/Controller Recordings/<window> <date>.mp4 (recording-name.py).
A small "REC" / "Saved" flash shows in the top-right corner (quickshell RecFlash.qml).
Reads the controllers without grabbing them: games still get the button too.

~/.config/controller-record/config (KEY=value, all optional):
    BUTTON=BTN_TL2      evdev button or key name (learn sets it). KEY_F13 etc. work too: a paddle
                        mapped to a key in the controller's own software (8BitDo) arrives on the
                        controller's keyboard interface, which is read as well (never a real keyboard)
                        A combo joins names with +, e.g. BTN_SELECT+BTN_TR: it fires when the last of
                        them goes down while the others are held (learn: hold them all, then let go)
    AUDIO=desktop       desktop | mic | none
    OUTPUT=focused      focused, or an output name like DP-1
"""
import os
import select
import signal
import subprocess
import sys
import time
from datetime import datetime

HOME = os.path.expanduser("~")
CONF_DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME") or HOME + "/.config", "controller-record")
CONF = os.path.join(CONF_DIR, "config")
OUT_DIR = os.path.join(HOME, "Videos", "Controller Recordings")
UNIT = "controller-record.service"
DEFAULTS = {"BUTTON": "", "AUDIO": "desktop", "OUTPUT": "focused"}


def conf():
    c = dict(DEFAULTS)
    try:
        for line in open(CONF):
            k, sep, v = line.strip().partition("=")
            if sep and not k.startswith("#"):
                c[k.strip()] = v.strip()
    except FileNotFoundError:
        pass
    return c


def set_conf(key, val):
    os.makedirs(CONF_DIR, exist_ok=True)
    lines = []
    try:
        lines = [l for l in open(CONF) if not l.startswith(key + "=")]
    except FileNotFoundError:
        lines = ["# controller-record.py settings (see the script's header)\n"]
    lines.append(f"{key}={val}\n")
    open(CONF, "w").writelines(lines)


def notify(title, body=""):
    subprocess.Popen(["notify-send", "-a", "Controller recording", "-i", "media-record", title, body],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def flash(what, output):
    subprocess.Popen(["qs", "ipc", "call", "recflash", "flash", what, output or ""],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ------------------------------------------------------------------ controllers
def _port(d):
    # "usb-0000:0f:00.3-2/input1" -> "usb-0000:0f:00.3-2": one physical controller's interfaces share it
    return (d.phys or "").split("/input")[0]


def gamepads():
    """The controllers, plus the keyboard interfaces that belong to them.

    Some controllers (8BitDo Ultimate 2) show up as a gamepad and a keyboard on the same USB port.
    Their own software can map a back paddle to a key such as F13, which then comes in on the keyboard
    interface: that gives the paddle a code of its own (in X-input mode the pad half has none).
    A keyboard interface is only read when it sits on a controller's port, never a real keyboard."""
    import evdev
    e = evdev.ecodes
    pads, others = [], []
    for p in evdev.list_devices():
        try:
            d = evdev.InputDevice(p)
            caps = d.capabilities()
        except OSError:
            continue
        keys = caps.get(e.EV_KEY, [])
        if e.BTN_SOUTH in keys and any(c == e.ABS_X for c, _ in caps.get(e.EV_ABS, [])):
            pads.append(d)
        elif keys:
            others.append(d)
        else:
            d.close()
    ports = {_port(d) for d in pads if _port(d)}
    for d in others:
        if _port(d) in ports:
            pads.append(d)
        else:
            d.close()
    return pads


def code_of(name):
    import evdev
    return evdev.ecodes.ecodes.get(name)


def combo_of(text):
    """The set of codes a BUTTON setting names (one button or a+b+...); None if empty or unknown."""
    codes = [code_of(n.strip()) for n in text.split("+") if n.strip()]
    return set(codes) if codes and None not in codes else None


def name_of(code):
    import evdev
    n = evdev.ecodes.BTN.get(code) or evdev.ecodes.KEY.get(code) or str(code)
    return n[0] if isinstance(n, (list, tuple)) else n


# ------------------------------------------------------------------ recording
class Recorder:
    def __init__(self):
        self.proc = None
        self.output = ""
        self.file = ""
        self.started = 0.0

    def render_node(self):
        best, vram = "/dev/dri/renderD128", -1   # the card with the most VRAM (dGPU, not the iGPU)
        for n in sorted(os.listdir("/dev/dri")):
            if n.startswith("renderD"):
                try:
                    v = int(open(f"/sys/class/drm/{n}/device/mem_info_vram_total").read())
                except (OSError, ValueError):
                    v = 0
                if v > vram:
                    best, vram = "/dev/dri/" + n, v
        return best

    def focused_output(self, want):
        if want and want != "focused":
            return want
        try:
            import json
            out = subprocess.run(["niri", "msg", "--json", "focused-output"], capture_output=True, text=True,
                                 timeout=3).stdout
            return json.loads(out)["name"]
        except Exception:
            return ""

    def audio_arg(self, mode):
        q = lambda *a: subprocess.run(["pactl", *a], capture_output=True, text=True).stdout.strip()
        if mode == "desktop":
            return ["--audio=" + q("get-default-sink") + ".monitor"]
        if mode == "mic":
            return ["--audio=" + q("get-default-source")]
        return []

    def start(self, c):
        os.makedirs(OUT_DIR, exist_ok=True)
        self.output = self.focused_output(c["OUTPUT"])
        # "<window on that monitor> <date>.mp4", "(1)" etc. if taken (shared with the Screen Recorder)
        try:
            self.file = subprocess.run([os.path.expanduser("~/scripts/recording-name.py"), OUT_DIR, self.output],
                                       capture_output=True, text=True, timeout=5, check=True).stdout.strip()
        except Exception:
            self.file = ""
        if not self.file:
            self.file = os.path.join(OUT_DIR, datetime.now().strftime("%Y-%m-%d %H-%M-%S") + ".mp4")
        cmd = ["wf-recorder", "-y", "-c", "h264_vaapi", "-d", self.render_node(), "-f", self.file]
        if self.output:
            cmd += ["-o", self.output]
        cmd += self.audio_arg(c["AUDIO"])
        log = open(os.path.join(CONF_DIR, "last.log"), "w")
        self.proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=log, stderr=log)
        self.started = time.monotonic()
        time.sleep(0.6)
        if self.proc.poll() is not None:   # died at once (bad output / encoder): say so
            self.proc = None
            flash("error", self.output)
            notify("Recording failed", f"See {CONF_DIR}/last.log")
            return
        flash("on", self.output)

    def stop(self):
        if not self.proc:
            return
        self.proc.send_signal(signal.SIGINT)
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()
        self.proc = None
        flash("off", self.output)
        notify("Recording saved", self.file)

    def toggle(self, c):
        if self.proc and self.proc.poll() is None:
            self.stop()
        else:
            self.proc = None
            self.start(c)


def run():
    os.makedirs(CONF_DIR, exist_ok=True)
    rec = Recorder()
    signal.signal(signal.SIGTERM, lambda *_: (rec.stop(), sys.exit(0)))
    pads, held, last_scan, last_press = {}, {}, 0.0, 0.0
    c, conf_mtime = conf(), 0.0
    while True:
        now = time.monotonic()
        if now - last_scan > 3:            # hotplug + config changes, every 3 s
            last_scan = now
            try:
                m = os.path.getmtime(CONF)
            except OSError:
                m = 0.0
            if m != conf_mtime:
                c, conf_mtime = conf(), m
            for d in gamepads():
                if d.path in pads:
                    d.close()
                else:
                    pads[d.path] = d
        combo = combo_of(c["BUTTON"])
        if not pads:
            time.sleep(3)
            continue
        r, _, _ = select.select(list(pads.values()), [], [], 3)
        for d in r:
            try:
                events = list(d.read())
            except OSError:                # controller gone
                pads.pop(d.path, None)
                held.pop(d.path, None)
                continue
            down = held.setdefault(d.path, set())
            for ev in events:
                if ev.type != 1:
                    continue
                if ev.value == 0:
                    down.discard(ev.code)
                    continue
                if ev.value != 1:          # 2 = key repeat
                    continue
                down.add(ev.code)
                if combo and ev.code in combo and combo <= down and time.monotonic() - last_press > 1:
                    last_press = time.monotonic()
                    rec.toggle(c)
        if rec.proc and rec.proc.poll() is not None:   # wf-recorder ended by itself (output gone)
            rec.proc = None
            flash("off", rec.output)
            notify("Recording stopped", rec.file)


def learn():
    pads = gamepads()
    if not pads:
        print("No controller found: connect one and run this again.")
        return 1
    import evdev
    print("Press the button, or hold the combo, that should start / stop recordings, then let go (20 s)…")
    end = time.monotonic() + 20
    down, seen = set(), []
    while time.monotonic() < end:
        r, _, _ = select.select(pads, [], [], 0.5)
        for d in r:
            for ev in d.read():
                if ev.type != evdev.ecodes.EV_KEY:
                    continue
                if ev.value == 1:
                    down.add(ev.code)
                    if ev.code not in seen:
                        seen.append(ev.code)
                elif ev.value == 0 and ev.code in down:
                    down.discard(ev.code)
                    if not down:           # everything let go: save what was held
                        n = "+".join(name_of(code) for code in seen)
                        set_conf("BUTTON", n)
                        print(f"Saved: {n} ({d.name}). The service picks it up within 3 s.")
                        return 0
    print("Nothing pressed. (Some extra buttons send nothing to Linux; then map them to another button in"
          " 8BitDo's software.)")
    return 1


def systemctl(*a):
    return subprocess.run(["systemctl", "--user", *a], capture_output=True, text=True)


def main(argv):
    cmd = argv[1] if len(argv) > 1 else "toggle"
    if cmd == "run":
        run()
    elif cmd == "learn":
        return learn()
    elif cmd == "status":
        print("on" if systemctl("is-active", UNIT).stdout.strip() == "active" else "off")
    elif cmd in ("on", "off", "toggle"):
        active = systemctl("is-active", UNIT).stdout.strip() == "active"
        want = (not active) if cmd == "toggle" else cmd == "on"
        if want:
            systemctl("enable", "--now", UNIT)
            b = conf()["BUTTON"]
            notify("Controller recording on",
                   f"{b} starts / stops a recording" if b else "No button yet: run controller-record.py learn")
        else:
            systemctl("disable", "--now", UNIT)
            notify("Controller recording off")
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
