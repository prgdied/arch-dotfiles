# Touch mode and controller

Use the desktop without a mouse and keyboard: a touchscreen (laptop, tablet, Steam Deck, or a
phone streaming the desktop with Moonlight/Artemis) or a gamepad from the couch. Everything is off
until you use it, and games never see the controller while a menu or mouse mode has it.

## Touch mode

Turn it on or off with **Touch Mode** in rofi's Scripts list (or `~/scripts/touch-mode.sh`).
While it's on, its screens get:

- a **bigger bar** (easier to tap)
- a **☰ handle** in the top-right corner: tap = action sheet, hold = action sheet already pinned
- **swipe gestures** on the touchscreen
- a **3-finger tap** for the on-screen keyboard

### Gestures

These are the defaults; see [Changing binds](#changing-binds).

| Gesture | Does |
|---|---|
| 1 finger in from the left / right edge | previous / next column |
| 1 finger down from the top edge | action sheet (again: close it) |
| 1 finger up from the bottom edge | overview |
| 2 fingers ← / → | next / previous column |
| 2 fingers ↑ / ↓ | workspace below / above |
| 3 fingers ← / → | column narrower / wider |
| 3 fingers ↑ / ↓ | fullscreen / float or tile the window |
| 4 fingers ← / → / ↑ / ↓ | nothing yet: free to assign |
| 3-finger tap | on-screen keyboard |

Phone streaming: in Artemis use **Multi-touch** mode and turn off its own 3-finger keyboard
gesture. Moonlight's mouse modes send no touches, so only ☰ and the sheet work there.

### Action sheet

A grid of window actions (close, fullscreen, float, widths, move between columns, workspaces and
monitors), plus Screenshot, Keyboard, Apps (rofi) and live hardware stats.

**Controls** opens *Gestures & controls*: what every gesture and button does right now, in tabs
for Touch, Sheet, Keyboard, Mouse mode and Mouse + menu. It opens on the mode you came from; flip
through the tabs with a tap, the D-pad on the tab row, or LT / RT (mouse mode off). Binds you
changed are marked with a dot. **Tap a row to change it** (see [Changing binds](#changing-binds));
**Reset all** (tap twice), **Edit binds** and **Options** are at the bottom.

- The **pin** in its top-right corner keeps the sheet open after window actions, so you can do
  several in a row. While pinned, the area around the sheet reaches your windows.
- **◐** next to the pin: solid → dim → see-through, like the keyboard's. **Hold ◐** to hide the
  sheet until you let go (handy while pinned, to see the window you're working on).
- Closes on: a tap outside it (when not pinned), the top-edge swipe, or Exit touch.

### On-screen keyboard

A real keyboard to the system (Super shortcuts work too).

- **Shift, Ctrl, Alt, Super, Fn** are sticky: tap = next key only, tap again = locked, again = off.
- **Size key** (right of `/`): small / large / full. Full is phone-style, edge to edge.
- **◐**: solid → dim → see-through. **Hold ◐** to hide the keyboard until you let go.
- **⌄** closes it, and so does **Esc on a real keyboard** (the Esc still reaches your app). Keys type when your finger lifts; 3+ fingers on it are a gesture, not typing.
- Opened while rofi is up, it closes together with rofi.
- **Tap the Arch icon** in the bar (touch mode): rofi opens with the keyboard, in the size you used last. Tap it again, or beside rofi, to close both. A keyboard that was already open stays open.

## Controller

Without a menu or mouse mode, the controller belongs to your game; only the two hold buttons are
watched.

| Hold (0.6 s) | Does |
|---|---|
| **Select** | action sheet |
| **Start** | mouse mode on / off (a popup shows which) |

The hold buttons can be changed in the options (Select, Start or Guide).

### Action sheet

| Button | Does |
|---|---|
| D-pad / left stick | move the highlight |
| A | press |
| B | back / close |
| X | pin / unpin |
| Y | on-screen keyboard |
| LB (held) | Super |
| Right stick click | ◐ solid / dim / see-through; hold = hide the sheet until released |
| Start / Select | close |

### On-screen keyboard

| Button | Does |
|---|---|
| D-pad / left stick | move between keys |
| A | type the key |
| B | Backspace |
| X | Space |
| Y | close the keyboard |
| LB (held) | Super (the keyboard's Super key lights up; e.g. hold LB and type a number for Super+1) |
| RB | Shift: hold = held while you type, off when you let go; tap = next key only, tap again = locked, again = off |
| LT / RT | ← / → (hold to keep moving) |
| Right stick click | ◐ solid / dim / see-through; hold = hide the keyboard until released |
| Start / Select | Enter / Esc |

### Mouse mode

Defaults; every button here can be changed (see [Changing binds](#changing-binds)).

| Button | Does |
|---|---|
| Left stick | pointer |
| Right stick | scroll |
| A or RT | left click (hold = drag) |
| B or LT | right click |
| X | middle click |
| D-pad ↑ / ↓ | workspace above / below |
| D-pad ← / → | previous / next column |
| LB | overview (again: close it) |
| RB | app launcher (again: close it) |
| Start / Select | Enter / Esc |
| Y | on-screen keyboard |
| Stick clicks | nothing yet: free to assign |

### Mouse mode + a menu

Turn mouse mode on and open the sheet or the keyboard (either order). The menu keeps the D-pad and
face buttons, the mouse keeps the sticks and triggers (turn **Mouse + menu split** off in the
options to give the menu the whole controller instead, left stick included):

| Button | Does |
|---|---|
| D-pad, A / B / X / Y | the menu, as above |
| Left stick / right stick | pointer / scroll |
| RT / LT | left / right click (hold = drag) |
| LB (held) | Super |
| RB | Shift (keyboard) |
| Right stick click | sheet / keyboard: ◐ / hold to hide (as above) |

Moving and resizing windows: pin the sheet, then **LB + RT drag** moves a window and **LB + LT
drag** resizes it (niri's Super+drag). Use the sheet's buttons for widths, columns and workspaces
in between.

## Changing binds

Quickest: ☰ → **Controls**, tap the row (or highlight it and press A), then tap what it should
do; **Default** puts that one back. Rows that can't change have no outline. The stick and trigger
swaps flip with a tap.

For everything at once, or a custom command: `~/scripts/touch-mode.sh binds` (also: ☰ → Controls
→ **Edit binds**, or **k** in the options; opens full width).
Pick a gesture or button by number, then what it should do: column / workspace / monitor
navigation, overview, fullscreen, float, widths, close window, the sheet, the keyboard, the app
launcher, screenshot, volume, nothing, or (controller) clicks, Enter, Esc and Super. **c** sets a
custom shell command instead.

- Changeable: every touch gesture and every **mouse-mode** button. The action sheet's and the
  keyboard's own buttons stay fixed (A presses, B goes back, the D-pad moves), so a menu can
  never end up with no way to use it or leave it. Two menu-side options: swap the sticks
  (pointer / scroll) and swap the triggers' clicks while a menu is open.
- Only what you change is saved, in `~/.config/touch-mode/binds`. **Reset all** on the Controls
  page, **r** in the editor, or deleting that file puts every default back. Changes apply right away.
- From scripts: `~/scripts/input/binds.py list | set SLOT ACTION | reset [SLOT]`.

## Settings

`~/scripts/touch-mode.sh options` (also: rofi "Touch Mode" `--options`, or ☰ → Controls →
Options; opens full width). Changes apply right away.

| Setting | Default | |
|---|---|---|
| Screens | auto | which screens get touch mode: auto, all, or pick displays |
| ☰ handle | auto | auto hides it where only a controller can reach it; on; off |
| Bar size | 1.5 | 1 / 1.5 / 2 |
| Bar widgets | auto | hardware stats + weather on that bar: auto / hide / show |
| Gestures | on | off = ☰ and the sheet only |
| Edge zone | medium | how close to the edge 1-finger swipes must start |
| Turn the screen with the device | on | built-in screen, only with a rotation sensor (`iio-sensor-proxy`); off = normal position |
| Turn on at login | off | for tablets, Steam Deck, touchscreen laptops |
| Keyboard tap fingers | 3 | 4 if a 3-finger tap opens your phone's own keyboard |
| Keyboard pushes windows up | on | off = it floats over them |
| Keyboard size | small | small / large / full |
| Hold for the sheet / mouse mode | Select / Start | Select, Start, Guide or off |
| Turn on when a controller connects | off | off again when the last one disconnects |
| Turn on when a stream starts | off | Sunshine/Moonlight; off when the client leaves |
| Mouse + menu split | on | off = a menu opened in mouse mode gets the whole controller |

**Screens, auto:** a stream's screen while streaming (Sunshine's `output_name`), else a laptop's
built-in display, else the focused screen. A controller turning touch mode on at the desk uses
the screen in front of you.
