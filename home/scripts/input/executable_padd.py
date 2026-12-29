#!/usr/bin/env python3
"""Controller helper for quickshell (Controller.qml runs it; one line per message).

Listens to every gamepad (hotplug, incl. Sunshine's virtual pads). Normally it only watches for
the two hold buttons, so games see the controller as usual:
    hold SHEET button  -> "hold sheet"     (quickshell opens the action sheet)
    hold MOUSE button  -> mouse mode on/off (handled here, "mouse on|off" is printed for the popup)
While quickshell has a menu open ("ui sheet|osk") or mouse mode is on, the pads are grabbed
(exclusive: the game underneath sees nothing) and translated:
    menus:  "nav up|down|left|right" (D-pad / left stick, repeats while held),
            "btn a|b|x|y|lb|rb|lt|rt|start|select" (short presses)
    mouse:  left stick pointer, right stick scroll; every button is set in binds.py (defaults: A / RT
            click (hold = drag), B / LT right click, X middle click, D-pad workspaces / columns,
            LB overview, RB app launcher, Start Enter, Select Esc, Y keyboard); "act keyboard|sheet"
            asks quickshell for those two
    both (mouse mode on + the action sheet open): the sheet keeps the D-pad and face buttons
            (nav / btn as above), the pointer keeps the sticks; RT left click, LT right click
            (hold = drag), LB held = Super (niri: Super+drag moves a window, Super+right-drag
            resizes it). Pads stay grabbed throughout, so games still see nothing.
            Same with the on-screen keyboard open: D-pad + face buttons (and RB Shift) stay with the
            keyboard, sticks = pointer / scroll, RT / LT click (instead of the ← / → keys).
LB in the sheet and the keyboard (with or without mouse mode) is always Super, held while LB is
("super 1|0" is printed so the keyboard can show it). Keyboard: LT / RT repeat while held (without
mouse mode), right stick click "btn rs" / release "btn rs_up" (◐ / hold to hide; keyboard and sheet).
"ui lock" = the lock screen is up with its keyboard closed (Y opens it, then "ui osk"): pads stay
grabbed, so no button reaches a game or a mouse-mode shortcut behind the lock.
stdin: "ui none|sheet|osk|lock", "cfg sheet=select mouse=start hybrid=on" (select|start|guide|off; hybrid
on|off = the split above, or menus take the whole controller in mouse mode too), "mouse off"
stdout also: "pads N" when the number of controllers changes, "kind xbox|sony" when the controller in use
changes button layout (PlayStation pads: vendor 054c, also Sunshine's virtual DualSense; others get Xbox labels), "error ..." on problems,
"active" at most every ACTIVE_EVERY s while a pad is used (button, D-pad, stick/trigger past
half way), grabbed or not: quickshell's idle handling counts it as input (Idle.qml).
"""
import os
import select
import subprocess
import sys
import time

try:
    import evdev
    from evdev import UInput, ecodes as e
except ImportError:
    print("error python-evdev missing", flush=True)
    sys.exit(1)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import binds  # noqa: E402  mouse-mode buttons + stick/trigger swaps (defaults + ~/.config/touch-mode/binds)

bind = binds.load()
bind_mtime = binds.mtime()

HOLD = 0.6            # seconds a hold button must be held
ACTIVE_EVERY = 10.0   # "active" throttle (idle steps are minutes long)
DEAD = 0.15           # stick deadzone
POINTER = 1500        # px/s at full tilt
SCROLL = 14           # notches/s at full tilt
REPEAT_DELAY, REPEAT_RATE = 0.35, 0.09
OWN = ("quickshell virtual", "Quickshell")

HOLDKEYS = {"select": e.BTN_SELECT, "start": e.BTN_START, "guide": e.BTN_MODE}
cfg = {"sheet": e.BTN_SELECT, "mouse": e.BTN_START}
hybrid_on = True      # PAD_HYBRID: off = a menu opened in mouse mode gets the whole controller
ui = "none"
mouse = False


def say(*a):
    print(*a, flush=True)


try:
    vdev = UInput({
        e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE, e.KEY_UP, e.KEY_DOWN, e.KEY_LEFT, e.KEY_RIGHT,
                   e.KEY_ENTER, e.KEY_ESC, e.KEY_LEFTMETA],
        e.EV_REL: [e.REL_X, e.REL_Y, e.REL_WHEEL, e.REL_HWHEEL, e.REL_WHEEL_HI_RES, e.REL_HWHEEL_HI_RES],
    }, name="quickshell virtual pointer")
except Exception as err:
    say(f"error {err}")
    sys.exit(1)


def vkey(code, val):
    vdev.write(e.EV_KEY, code, val)
    vdev.syn()


class Pad:
    def __init__(self, dev):
        self.dev = dev
        self.grabbed = False
        sony = dev.info.vendor == 0x054C
        self.kind = "sony" if sony else "xbox"   # for the on-screen button labels (quickshell)
        # xpad reports Xbox X/Y as BTN_NORTH/BTN_WEST (BTN_X/BTN_Y); Sony's triangle is NORTH
        self.names = {e.BTN_SOUTH: "a", e.BTN_EAST: "b", e.BTN_TL: "lb", e.BTN_TR: "rb",
                      e.BTN_TL2: "lt", e.BTN_TR2: "rt", e.BTN_START: "start", e.BTN_SELECT: "select",
                      e.BTN_MODE: "guide", e.BTN_THUMBL: "ls", e.BTN_THUMBR: "rs",
                      e.BTN_NORTH: "y" if sony else "x", e.BTN_WEST: "x" if sony else "y"}
        self.abs = {}
        for code, info in dev.capabilities().get(e.EV_ABS, []):
            self.abs[code] = info
        self.axis = {}            # code -> -1..1 (sticks) / 0..1 (triggers)
        self.down = {}            # button code -> press time (None once used as a hold)
        self.hat = [0, 0]
        self.dpad_btn = {}
        self.trig = {"lt": False, "rt": False}
        self.digital_trig = e.BTN_TL2 in dev.capabilities().get(e.EV_KEY, [])

    def norm(self, code, val):
        info = self.abs.get(code)
        if not info or info.max == info.min:
            return 0.0
        if code in (e.ABS_Z, e.ABS_RZ, e.ABS_BRAKE, e.ABS_GAS):
            return (val - info.min) / (info.max - info.min)
        return (2 * (val - info.min) / (info.max - info.min)) - 1

    def stick(self, x, y):
        vx, vy = self.axis.get(x, 0.0), self.axis.get(y, 0.0)
        mag = (vx * vx + vy * vy) ** 0.5
        if mag < DEAD:
            return 0.0, 0.0
        k = ((min(mag, 1) - DEAD) / (1 - DEAD)) ** 2 / mag   # deadzone + curve: fine control near centre
        return vx * k, vy * k

    def grab(self, on):
        if on == self.grabbed:
            return
        try:
            self.dev.grab() if on else self.dev.ungrab()
            self.grabbed = on
        except OSError:
            pass


pads = {}                 # path -> Pad
others = set()            # devices already checked that aren't gamepads (opening every device
                          # each scan took ~330 ms and made mouse mode jump every 2 s)
last_scan = 0.0


def is_pad(d):
    if d.name.startswith(OWN):
        return False
    caps = d.capabilities()
    return e.BTN_SOUTH in caps.get(e.EV_KEY, []) and any(c == e.ABS_X for c, _ in caps.get(e.EV_ABS, []))


def drop(path):
    """A controller went away. Anything it was holding through the virtual pointer (A = drag in mouse
    mode, LB = Super in the sheet / keyboard) would otherwise stay pressed until the next mode change."""
    pad = pads.pop(path, None)
    if pad is None:
        return
    release_virtual()
    pad.down.clear()
    try:
        pad.dev.close()
    except OSError:
        pass


def scan():
    global last_scan
    last_scan = time.monotonic()
    paths = set(evdev.list_devices())
    changed = False
    for p in list(pads):
        if p not in paths:
            drop(p)
            changed = True
    others.intersection_update(paths)
    for p in paths - set(pads) - others:
        try:
            d = evdev.InputDevice(p)
        except OSError:
            continue
        if is_pad(d):
            pads[p] = Pad(d)
            set_kind(pads[p].kind)
            changed = True
        else:
            others.add(p)
            d.close()
    if changed:
        say(f"pads {len(pads)}")
        regrab()


def hybrid():
    """Mouse mode with the action sheet or keyboard open: menu on D-pad + face buttons, pointer on
    the sticks, clicks on the triggers."""
    return hybrid_on and mouse and ui in ("sheet", "osk", "lock")


def super_key(val):
    vkey(e.KEY_LEFTMETA, val)
    say(f"super {val}")                   # the on-screen keyboard lights its Super key


def release_virtual():
    for b in (e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE):
        vkey(b, 0)
    super_key(0)
    trig_rep.clear()


def regrab():
    for pad in pads.values():
        pad.grab(ui != "none" or mouse)


def set_mouse(on):
    global mouse
    if on == mouse:
        return
    mouse = on
    if not on:
        release_virtual()
    regrab()
    say("mouse on" if on else "mouse off")


def niri(*args):
    subprocess.Popen(["niri", "msg", "action", *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ---- menu navigation (D-pad + left stick, with repeat) ----
nav_dir, nav_next = None, 0.0


def nav_state():
    """Direction currently held on any pad (D-pad first, then left stick)."""
    for pad in pads.values():
        hx, hy = pad.hat
        for code, dx, dy in ((e.BTN_DPAD_LEFT, -1, 0), (e.BTN_DPAD_RIGHT, 1, 0),
                             (e.BTN_DPAD_UP, 0, -1), (e.BTN_DPAD_DOWN, 0, 1)):
            if pad.dpad_btn.get(code):
                hx, hy = dx, dy
        if hx or hy:
            return "left" if hx < 0 else "right" if hx > 0 else "up" if hy < 0 else "down"
        if hybrid():
            continue                      # the left stick moves the pointer then
        x, y = pad.axis.get(e.ABS_X, 0.0), pad.axis.get(e.ABS_Y, 0.0)
        if max(abs(x), abs(y)) > 0.6:
            return ("left" if x < 0 else "right") if abs(x) > abs(y) else ("up" if y < 0 else "down")
    return None


def tick_nav(now):
    global nav_dir, nav_next
    d = nav_state() if ui != "none" else None
    if d != nav_dir:
        nav_dir = d
        if d:
            say("nav " + d)
            nav_next = now + REPEAT_DELAY
    elif d and now >= nav_next:
        say("nav " + d)
        nav_next = now + REPEAT_RATE


# ---- mouse mode motion ----
acc = [0.0, 0.0, 0.0, 0.0]    # fractional x, y, wheel, hwheel (hi-res units)


def tick_mouse(dt):
    if not mouse or (ui != "none" and not hybrid()):
        return
    px = py = sx = sy = 0.0
    for pad in pads.values():
        lx, ly = pad.stick(e.ABS_X, e.ABS_Y)
        rx, ry = pad.stick(e.ABS_RX, e.ABS_RY)
        if bind["mouse_sticks"] == "swapped":
            lx, ly, rx, ry = rx, ry, lx, ly
        px += lx; py += ly
        sx += rx; sy += ry
    acc[0] += px * POINTER * dt
    acc[1] += py * POINTER * dt
    acc[2] += -sy * SCROLL * 120 * dt
    acc[3] += sx * SCROLL * 120 * dt
    out = False
    for i, rel in ((0, e.REL_X), (1, e.REL_Y)):
        n = int(acc[i])
        if n:
            vdev.write(e.EV_REL, rel, n); acc[i] -= n; out = True
    for i, hi, lo in ((2, e.REL_WHEEL_HI_RES, e.REL_WHEEL), (3, e.REL_HWHEEL_HI_RES, e.REL_HWHEEL)):
        n = int(acc[i] / 30) * 30          # quarter notches
        if n:
            vdev.write(e.EV_REL, hi, n)
            acc[i] -= n
            out = True
    if out:
        vdev.syn()


CLICKS = {"left-click": e.BTN_LEFT, "right-click": e.BTN_RIGHT, "middle-click": e.BTN_MIDDLE}
TAPS = {"enter": e.KEY_ENTER, "escape": e.KEY_ESC}
DPAD = {e.BTN_DPAD_UP: "up", e.BTN_DPAD_DOWN: "down", e.BTN_DPAD_LEFT: "left", e.BTN_DPAD_RIGHT: "right"}


def pad_action(name, val):
    """Mouse mode (no menu): button "name" (a, lb, up...) pressed (1) / released (0) -> its bind."""
    act = bind.get("pad_" + name, "none")
    if act in CLICKS:
        vkey(CLICKS[act], val)
    elif act == "super":
        super_key(val)
    elif val != 1 or act == "none":
        return
    elif act in TAPS:
        vkey(TAPS[act], 1); vkey(TAPS[act], 0)
    elif act in ("keyboard", "sheet"):
        say("act " + act)                 # quickshell opens it as "by controller"
    elif (binds.shell(act) or "").startswith("niri msg action "):
        niri(*binds.shell(act)[len("niri msg action "):].split())
    else:
        subprocess.Popen(["sh", "-c", binds.shell(act)], stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
trig_rep = {}     # keyboard: held trigger -> next repeat time ("btn lt" / "btn rt" again)


def tick_trig(now):
    if ui != "osk" or hybrid():
        trig_rep.clear()
        return
    for name, t in list(trig_rep.items()):
        if now >= t:
            say("btn " + name)
            trig_rep[name] = now + REPEAT_RATE


def button(pad, name, val):
    """A (non-hold) button changed. val 1 press, 0 release (short presses only for hold keys)."""
    if ui in ("sheet", "osk") and name == "lb":
        super_key(val)                    # LB = Super while held (niri Super+drag / Super+key)
        return
    if (ui == "osk" and name in ("rs", "rb", "a")) or (ui == "sheet" and name == "rs"):
        # press + release: R-stick ◐ / hold to hide (keyboard and sheet), RB Shift tap / hold (keyboard),
        # A on the keyboard (held on a key with a hold value: top row → digits…)
        say("btn " + name if val else "btn " + name + "_up")
        return
    if ui == "osk" and name in ("lt", "rt") and not hybrid():   # ← / →, repeating while held
        if val:
            say("btn " + name)
            trig_rep[name] = time.monotonic() + REPEAT_DELAY
        else:
            trig_rep.pop(name, None)
        return
    if hybrid():
        if name in ("rt", "lt"):
            left = "lt" if bind["menu_triggers"] == "swapped" else "rt"
            vkey(e.BTN_LEFT if name == left else e.BTN_RIGHT, val)
        elif val == 1:
            say("btn " + name)
        return
    if ui != "none":
        if val == 1:
            say("btn " + name)
        return
    if mouse:
        pad_action(name, val)


def holdable(code):
    return code in (cfg["sheet"], cfg["mouse"])


last_active = 0.0


kind_now = ""


def set_kind(k):
    global kind_now
    if k != kind_now:
        kind_now = k
        say(f"kind {k}")


def activity(ev, pad):
    """True for a deliberate input: not stick drift / resting triggers."""
    if ev.type == e.EV_KEY:
        return ev.value == 1
    if ev.type == e.EV_ABS:
        if ev.code in (e.ABS_HAT0X, e.ABS_HAT0Y):
            return ev.value != 0
        return abs(pad.norm(ev.code, ev.value)) > 0.5
    return False


def on_event(pad, ev):
    global last_active
    now = time.monotonic()
    if pad.kind != kind_now and activity(ev, pad):
        set_kind(pad.kind)
    if now - last_active >= ACTIVE_EVERY and activity(ev, pad):
        last_active = now
        say("active")
    if ev.type == e.EV_KEY:
        code, val = ev.code, ev.value
        if val == 2:
            return
        if code in (e.BTN_DPAD_UP, e.BTN_DPAD_DOWN, e.BTN_DPAD_LEFT, e.BTN_DPAD_RIGHT):
            pad.dpad_btn[code] = val
            if mouse and ui == "none":
                pad_action(DPAD[code], val)
            return
        name = pad.names.get(code)
        if name is None:
            return
        if name in ("lt", "rt"):
            pad.trig[name] = bool(val)
        if holdable(code):
            if val == 1:
                pad.down[code] = now
            else:
                t = pad.down.pop(code, None)
                if t is not None and (pad.grabbed or mouse):   # short press while we own the pad
                    button(pad, name, 1)
                    button(pad, name, 0)
            return
        button(pad, name, val)
    elif ev.type == e.EV_ABS:
        if ev.code in (e.ABS_HAT0X, e.ABS_HAT0Y):
            i = 0 if ev.code == e.ABS_HAT0X else 1
            names = ("left", "right") if i == 0 else ("up", "down")
            old, pad.hat[i] = pad.hat[i], ev.value
            if mouse and ui == "none" and old != ev.value:
                if old:
                    pad_action(names[old > 0], 0)
                if ev.value:
                    pad_action(names[ev.value > 0], 1)
        else:
            v = pad.norm(ev.code, ev.value)
            pad.axis[ev.code] = v
            for code, name in ((e.ABS_Z, "lt"), (e.ABS_RZ, "rt")):     # analog triggers as buttons
                if ev.code == code and not pad.digital_trig:
                    pressed = pad.trig[name]
                    if v > 0.5 and not pressed:
                        pad.trig[name] = True; button(pad, name, 1)
                    elif v < 0.3 and pressed:
                        pad.trig[name] = False; button(pad, name, 0)


def tick_holds(now):
    for pad in pads.values():
        for code, t in list(pad.down.items()):
            if t is not None and now - t >= HOLD:
                pad.down[code] = None           # used up: no short press on release
                if code == cfg["mouse"]:
                    set_mouse(not mouse)
                elif code == cfg["sheet"]:
                    say("hold sheet")


def command(line):
    global ui
    parts = line.split()
    if not parts:
        return
    if parts[0] == "ui" and len(parts) > 1:
        if parts[1] != ui:
            release_virtual()             # nothing stays held across a mode change (Super, a drag)
        ui = parts[1]
        regrab()
    elif parts[0] == "mouse":
        set_mouse(parts[1:] == ["on"] if parts[1:] != ["toggle"] else not mouse)
    elif parts[0] == "cfg":
        for kv in parts[1:]:
            k, _, v = kv.partition("=")
            if k in cfg:
                cfg[k] = HOLDKEYS.get(v, -1)
            elif k == "hybrid":
                global hybrid_on
                hybrid_on = v != "off"


scan()
say("ready")
last = time.monotonic()
stdin_fd = sys.stdin.fileno()
os.set_blocking(stdin_fd, False)
buf = b""
while True:
    fds = {pad.dev.fd: pad for pad in pads.values()}
    moving = mouse or nav_dir is not None or bool(trig_rep) or any(t is not None for p in pads.values() for t in p.down.values())
    r, _, _ = select.select(list(fds) + [stdin_fd], [], [], 0.008 if moving else 0.5)
    now = time.monotonic()
    for fd in r:
        if fd == stdin_fd:
            chunk = os.read(stdin_fd, 4096)
            if not chunk:
                sys.exit(0)                     # quickshell went away
            buf += chunk
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                command(line.decode(errors="replace"))
            continue
        pad = fds[fd]
        try:
            for ev in pad.dev.read():
                on_event(pad, ev)
        except OSError:                          # unplugged
            drop(pad.dev.path)
            say(f"pads {len(pads)}")
    tick_holds(now)
    tick_nav(now)
    tick_trig(now)
    tick_mouse(min(now - last, 0.02))    # a late tick moves a normal step, never a jump
    last = now
    if now - last_scan > 2:
        scan()
        if binds.mtime() != bind_mtime:        # edited (binds.py menu / set / reset)
            release_virtual()
            bind, bind_mtime = binds.load(), binds.mtime()
