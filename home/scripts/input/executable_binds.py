#!/usr/bin/env python3
"""Touch gestures and controller mouse-mode buttons: what each one does.

The defaults live here; ~/.config/touch-mode/binds holds only what you changed (SLOT=ACTION lines),
so deleting that file (or "reset") brings every default back. Used by:
    touch-mode.sh  (lisgd gestures)       binds.py lisgd     -> one lisgd -g spec per line
    padd.py        (controller)           import binds; binds.load()  (re-read when the file changes)
    TouchSheet.qml (Gestures & controls)  binds.py json      -> tabs of [input, action, changed]
and by hand:
    binds.py list | set SLOT ACTION | reset [SLOT] | run SLOT | menu (the editor)
ACTION is one of the ids in ACTIONS, or "cmd:any shell command" (custom; editor or this file only).
The action sheet's and the on-screen keyboard's own buttons stay fixed (A press, B back, D-pad
moves...), so a menu can never end up without a way to use it or leave it; the two options at the
end (stick and trigger swaps) are the only menu-side changes.
"""
import json
import os
import subprocess
import sys

CONF_DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "touch-mode")
FILE = os.path.join(CONF_DIR, "binds")
HOME = os.path.expanduser("~")

N = "niri msg action "
# id: (label, shell command | special). Specials: none, keyboard / sheet (quickshell), and the
# controller-only ones (clicks, keys, Super) that need press + release.
ACTIONS = {
    "none":              ("Nothing", None),
    "column-left":       ("Previous column", N + "focus-column-left"),
    "column-right":      ("Next column", N + "focus-column-right"),
    "workspace-up":      ("Workspace above", N + "focus-workspace-up"),
    "workspace-down":    ("Workspace below", N + "focus-workspace-down"),
    "monitor-left":      ("Monitor to the left", N + "focus-monitor-left"),
    "monitor-right":     ("Monitor to the right", N + "focus-monitor-right"),
    "overview":          ("Overview", N + "toggle-overview"),
    "fullscreen":        ("Fullscreen on / off", N + "fullscreen-window"),
    "float":             ("Float / tile window", N + "toggle-window-floating"),
    "narrower":          ("Column narrower", N + "set-column-width -10%"),
    "wider":             ("Column wider", N + "set-column-width +10%"),
    "taller":            ("Window taller", N + "set-window-height +10%"),
    "shorter":           ("Window shorter", N + "set-window-height -10%"),
    "maximize":          ("Full width on / off", N + "maximize-column"),
    "center":            ("Center column", N + "center-column"),
    "move-workspace-up":   ("Move column to workspace above", N + "move-column-to-workspace-up"),
    "move-workspace-down": ("Move column to workspace below", N + "move-column-to-workspace-down"),
    "close":             ("Close window", N + "close-window"),
    "sheet":             ("Action sheet", "qs ipc call touch sheet"),
    "keyboard":          ("On-screen keyboard", "qs ipc call osk toggle"),
    "launcher":          ("App launcher (rofi)", "exec ~/scripts/quickshell/rofi-launcher.sh"),
    "screenshot":        ("Screenshot", f'"{HOME}/scripts/touch-screenshot.sh"'),
    "volume-up":         ("Volume up", "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"),
    "volume-down":       ("Volume down", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),
    "mute":              ("Mute on / off", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),
    # controller only
    "left-click":        ("Left click (hold = drag)", None),
    "right-click":       ("Right click", None),
    "middle-click":      ("Middle click", None),
    "enter":             ("Enter", None),
    "escape":            ("Esc", None),
    "super":             ("Super (held)", None),
}
PAD_ONLY = {"left-click", "right-click", "middle-click", "enter", "escape", "super"}

# slot: (group, input label, default). Gesture slots also carry their lisgd fingers,direction,edge.
SLOTS = {}
LISGD = {}


def _slot(sid, group, label, default, lisgd=None):
    SLOTS[sid] = (group, label, default)
    if lisgd:
        LISGD[sid] = lisgd


for sid, label, default, spec in (
        ("edge_left",   "1 finger, left edge →",  "column-left",   "1,LR,L"),
        ("edge_right",  "1 finger, right edge ←", "column-right",  "1,RL,R"),
        ("edge_bottom", "1 finger, bottom edge ↑", "overview",     "1,DU,B"),
        ("edge_top",    "1 finger, top edge ↓", "sheet",         "1,UD,T"),
        ("swipe2_left", "2 fingers ←", "column-right",   "2,RL,*"),
        ("swipe2_right", "2 fingers →", "column-left",   "2,LR,*"),
        ("swipe2_up",   "2 fingers ↑", "workspace-down", "2,DU,*"),
        ("swipe2_down", "2 fingers ↓", "workspace-up",   "2,UD,*"),
        ("swipe3_left", "3 fingers ←", "narrower",       "3,RL,*"),
        ("swipe3_right", "3 fingers →", "wider",         "3,LR,*"),
        ("swipe3_up",   "3 fingers ↑", "fullscreen",     "3,DU,*"),
        ("swipe3_down", "3 fingers ↓", "float",          "3,UD,*"),
        ("swipe4_left", "4 fingers ←", "none",           "4,RL,*"),
        ("swipe4_right", "4 fingers →", "none",          "4,LR,*"),
        ("swipe4_up",   "4 fingers ↑", "taller",         "4,DU,*"),
        ("swipe4_down", "4 fingers ↓", "shorter",        "4,UD,*")):
    _slot(sid, "touch", label, default, spec)

for sid, label, default in (
        ("pad_a", "A", "left-click"), ("pad_b", "B", "right-click"), ("pad_x", "X", "middle-click"),
        ("pad_y", "Y", "keyboard"),
        ("pad_up", "D-pad ↑", "workspace-up"), ("pad_down", "D-pad ↓", "workspace-down"),
        ("pad_left", "D-pad ←", "column-left"), ("pad_right", "D-pad →", "column-right"),
        ("pad_lb", "LB", "overview"), ("pad_rb", "RB", "launcher"),
        ("pad_lt", "LT", "right-click"), ("pad_rt", "RT", "left-click"),
        ("pad_start", "Start (short press)", "enter"), ("pad_select", "Select (short press)", "escape"),
        ("pad_ls", "Left stick click", "none"), ("pad_rs", "Right stick click", "none")):
    _slot(sid, "mouse", label, default)

OPTIONS = {   # menu-side choices: slot -> (label, default, {value: description})
    "mouse_sticks": ("Sticks", "normal", {"normal": "left = pointer, right = scroll",
                                          "swapped": "left = scroll, right = pointer"}),
    "menu_triggers": ("Triggers with a menu open (mouse mode)", "normal",
                      {"normal": "RT left click, LT right click", "swapped": "LT left click, RT right click"}),
}


def overrides():
    out = {}
    try:
        with open(FILE) as f:
            for line in f:
                k, sep, v = line.strip().partition("=")
                if sep and not k.startswith("#") and valid(k, v):
                    out[k] = v
    except OSError:
        pass
    return out


def load():
    """Every slot and option -> its action / value (defaults + your changes)."""
    cur = {s: d for s, (_, _, d) in SLOTS.items()}
    cur.update({o: d for o, (_, d, _) in OPTIONS.items()})
    cur.update(overrides())
    return cur


def mtime():
    try:
        return os.stat(FILE).st_mtime
    except OSError:
        return 0


def valid(slot, act):
    if slot in OPTIONS:
        return act in OPTIONS[slot][2]
    if slot not in SLOTS:
        return False
    if act.startswith("cmd:"):
        return len(act) > 4
    return act in ACTIONS and not (SLOTS[slot][0] == "touch" and act in PAD_ONLY)


def label(act):
    if act.startswith("cmd:"):
        return "Custom: " + act[4:]
    return ACTIONS.get(act, (act,))[0]


def shell(act):
    """The shell command for an action (None for none / controller-only ones)."""
    if act.startswith("cmd:"):
        return act[4:]
    return ACTIONS.get(act, (None, None))[1]


def save(changes):
    os.makedirs(CONF_DIR, exist_ok=True)
    tmp = FILE + ".tmp"
    with open(tmp, "w") as f:
        f.write("# touch-mode binds: only what differs from the defaults (binds.py menu; delete = all defaults)\n")
        for k in list(SLOTS) + list(OPTIONS):
            if k in changes:
                f.write(f"{k}={changes[k]}\n")
    os.replace(tmp, FILE)


def set_bind(slot, act):
    if not valid(slot, act):
        raise ValueError(f"{slot}: can't use {act}")
    ch = overrides()
    default = SLOTS[slot][2] if slot in SLOTS else OPTIONS[slot][1]
    if act == default:
        ch.pop(slot, None)
    else:
        ch[slot] = act
    save(ch)


def reset(slot=None):
    if slot is None:
        try:
            os.remove(FILE)
        except FileNotFoundError:
            pass
    else:
        ch = overrides()
        ch.pop(slot, None)
        save(ch)


def applied(slots):
    """Gestures run inside lisgd: restart it (touch-mode.sh refresh) when one of them changed."""
    if any(s is None or s in LISGD for s in slots):
        subprocess.run([os.path.join(HOME, "scripts", "touch-mode.sh"), "refresh"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ---------------------------------------------------------------- outputs
def lisgd_specs():
    cur = load()
    me = os.path.abspath(__file__)
    for sid, spec in LISGD.items():
        cmd = shell(cur[sid])
        if not cmd:
            continue
        if "," in cmd:                     # lisgd splits its -g on commas: go through "run"
            cmd = f"python3 {me} run {sid}"
        print(f"{spec},*,R,{cmd}")


def conf(key, default):
    try:
        with open(os.path.join(CONF_DIR, "config")) as f:
            for line in f:
                if line.startswith(key + "="):
                    default = line.strip().split("=", 1)[1]
    except OSError:
        pass
    return default


def tabs():
    cur = load()
    ch = overrides()
    sheet_key, mouse_key = conf("PAD_SHEET", "select"), conf("PAD_MOUSE", "start")
    tf = conf("TAP_FINGERS", "3")
    holds = []
    if sheet_key != "off":
        holds.append([f"Hold {sheet_key.capitalize()}", "Action sheet", False])
    if mouse_key != "off":
        holds.append([f"Hold {mouse_key.capitalize()}", "Mouse mode on / off", False])

    def rows(group):
        return [[lbl, label(cur[s]), s in ch, s] for s, (g, lbl, _) in SLOTS.items()
                if g == group]
    sticks = cur["mouse_sticks"] == "swapped"
    trig = cur["menu_triggers"] == "swapped"
    touch = [["Tap ☰", "Action sheet (hold: pin)", False],
             [f"{tf}-finger tap", "On-screen keyboard", False]] + rows("touch")
    mouse = holds + [["Left stick", "Scroll" if sticks else "Pointer", "mouse_sticks" in ch, "mouse_sticks"],
                     ["Right stick", "Pointer" if sticks else "Scroll", "mouse_sticks" in ch, "mouse_sticks"]] + rows("mouse")
    sheet = holds[:1] + [["D-pad / left stick", "Move the highlight", False], ["A", "Press", False],
                         ["B", "Back / close", False], ["X", "Pin / unpin", False],
                         ["Y", "On-screen keyboard", False], ["LB (held)", "Super", False],
                         ["Right stick click", "◐ (hold: hide)", False], ["Start / Select", "Close", False]]
    keyboard = [["D-pad / left stick", "Move between keys", False], ["A", "Type the key", False],
                ["B", "Backspace", False], ["X", "Space", False], ["Y", "Close the keyboard", False],
                ["LB (held)", "Super", False], ["RB", "Shift (hold / tap)", False],
                ["LT / RT", "← / → (hold repeats)", False], ["Right stick click", "◐ (hold: hide)", False],
                ["Start / Select", "Enter / Esc", False]]
    hybrid_off = conf("PAD_HYBRID", "on") == "off"
    hybrid = [["D-pad, A / B / X / Y", "The menu", False],
              ["Left stick", "Scroll" if sticks else "Pointer", "mouse_sticks" in ch, "mouse_sticks"],
              ["Right stick", "Pointer" if sticks else "Scroll", "mouse_sticks" in ch, "mouse_sticks"],
              ["RT", "Right click" if trig else "Left click (hold = drag)", "menu_triggers" in ch, "menu_triggers"],
              ["LT", "Left click (hold = drag)" if trig else "Right click", "menu_triggers" in ch, "menu_triggers"],
              ["LB (held)", "Super (+ drag: move)", False],
              ["RB", "Shift (keyboard)", False], ["Right stick click", "Keyboard ◐ (hold: hide)", False]]
    if hybrid_off:
        hybrid = [["Mouse + menu split", "Off (touch-mode options)", False],
                  ["Whole controller", "The menu (Sheet / Keyboard tabs)", False],
                  ["Menu closed", "Back to mouse mode", False]]
    osd = " · ".join(f"{SLOTS[s][1].split(' (')[0]} {label(cur[s]).split(' (')[0].lower()}"
                     for s in ("pad_a", "pad_y", "pad_lb", "pad_rb") if cur[s] != "none")
    # the sheet's tap-to-rebind picker: actions per kind of slot, current + default per slot
    picks = {"touch": [[a, ACTIONS[a][0]] for a in ACTIONS if a not in PAD_ONLY],
             "mouse": [[a, ACTIONS[a][0]] for a in ACTIONS]}
    slots = {s: {"label": lbl, "kind": g, "current": cur[s], "default": d} for s, (g, lbl, d) in SLOTS.items()}
    slots.update({o: {"label": lbl, "kind": "option", "current": cur[o], "default": d, "values": list(v)}
                  for o, (lbl, d, v) in OPTIONS.items()})
    return {"picks": picks, "slots": slots,
            "tabs": [{"id": "touch", "title": "Touch", "rows": touch},
                     {"id": "sheet", "title": "Sheet", "rows": sheet},
                     {"id": "keyboard", "title": "Keyboard", "rows": keyboard},
                     {"id": "mouse", "title": "Mouse mode", "rows": mouse},
                     {"id": "hybrid", "title": "Mouse + menu", "rows": hybrid}],
            "changed": len(ch),
            "osd": ("L stick scroll · R stick move" if sticks else "L stick move · R stick scroll") + " · " + osd}


# ---------------------------------------------------------------- editor
B, D, C, R = "\033[1m", "\033[2m", "\033[1;36m", "\033[0m"


def ask(prompt):
    try:
        return input(prompt).strip()
    except EOFError:
        return "q"


def pick_action(slot):
    group = SLOTS[slot][0]
    acts = [a for a in ACTIONS if not (group == "touch" and a in PAD_ONLY)]
    cur, default = load()[slot], SLOTS[slot][2]
    while True:
        print(f"\033[2J\033[H{B} {SLOTS[slot][1]}{R}   now: {label(cur)}   {D}(default: {label(default)}){R}\n")
        half = (len(acts) + 1) // 2
        for i in range(half):
            line = ""
            for j in (i, i + half):
                if j < len(acts):
                    mark = "✓" if acts[j] == cur else " "
                    line += f"  {C}{j + 1:>2}{R} {mark} {label(acts[j]):<32}"
            print(line)
        print(f"\n  {C} c{R}   custom shell command\n  {C} d{R}   back to the default\n  {C} q{R}   cancel\n")
        c = ask("  Number, then Enter: ")
        if c in ("q", ""):
            return None
        if c == "d":
            return default
        if c == "c":
            cmd = ask("  Command (runs with sh -c): ")
            return "cmd:" + cmd if cmd else None
        if c.isdigit() and 1 <= int(c) <= len(acts):
            return acts[int(c) - 1]


def menu():
    groups = [("touch", "Touch gestures"), ("mouse", "Controller: mouse mode")]
    while True:
        cur, ch = load(), overrides()
        keys = []
        print(f"\033[2J\033[H{B} Gestures & controller binds{R}   {D}({len(ch)} changed from the defaults){R}")
        for g, title in groups:
            print(f"\n  {B}\033[34m{title}{R}")
            for s, (gg, lbl, _) in SLOTS.items():
                if gg != g:
                    continue
                keys.append(s)
                star = f" {B}*{R}" if s in ch else ""
                print(f"  {C}{len(keys):>2}{R}  {lbl:<34} {label(cur[s])}{star}")
        print(f"\n  {B}\033[34mMenus (mouse mode){R}")
        for o, (lbl, _, vals) in OPTIONS.items():
            keys.append(o)
            star = f" {B}*{R}" if o in ch else ""
            print(f"  {C}{len(keys):>2}{R}  {lbl:<34} {vals[cur[o]]}{star}")
        print(f"\n  {D}* = changed. The sheet's and keyboard's own buttons are fixed.{R}")
        print(f"  {C} r{R}  reset everything to the defaults    {C}q{R}  done\n")
        c = ask("  Number to change, then Enter: ")
        if c in ("q", ""):
            return
        if c == "r":
            if ask("  Reset every bind to its default? [y/N] ").lower() == "y":
                reset()
                applied([None])
            continue
        if not (c.isdigit() and 1 <= int(c) <= len(keys)):
            continue
        k = keys[int(c) - 1]
        if k in OPTIONS:
            vals = list(OPTIONS[k][2])
            set_bind(k, vals[(vals.index(cur[k]) + 1) % len(vals)])
            continue
        act = pick_action(k)
        if act is not None:
            set_bind(k, act)
            applied([k])


def main(argv):
    cmd = argv[0] if argv else "list"
    if cmd == "lisgd":
        lisgd_specs()
    elif cmd == "json":
        print(json.dumps(tabs(), ensure_ascii=False))
    elif cmd == "list":
        cur, ch = load(), overrides()
        for s, (g, lbl, _) in SLOTS.items():
            print(f"{s:<14} {cur[s]:<20} {lbl}{'   (changed)' if s in ch else ''}")
        for o in OPTIONS:
            print(f"{o:<14} {cur[o]:<20} {OPTIONS[o][0]}{'   (changed)' if o in ch else ''}")
    elif cmd == "set" and len(argv) >= 3:
        try:
            set_bind(argv[1], " ".join(argv[2:]))
        except ValueError as err:
            sys.exit(str(err))
        applied([argv[1]])
    elif cmd == "reset":
        reset(argv[1] if len(argv) > 1 else None)
        applied([argv[1] if len(argv) > 1 else None])
    elif cmd == "run" and len(argv) > 1:
        c = shell(load().get(argv[1], "none"))
        if c:
            os.execvp("sh", ["sh", "-c", c])
    elif cmd == "menu":
        menu()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
