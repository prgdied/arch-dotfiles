# The bar, panels and lock screen (Quickshell)

Everything on screen that isn't a window (bar, panels, notifications, lock screen, on-screen keyboard, touch sheet) is one
[Quickshell](https://quickshell.org) configuration in QML. Source here: `home/private_dot_config/quickshell/`; installed: `~/.config/quickshell/`.

## Structure
```
shell.qml
├─ once:        Theme, NiriIpc, NotifStore, Lock, Idle, TouchSheet, Keyboard, Controller
└─ per screen:  bar  +  panels (built when opened)  +  click catcher  +  toasts  +  volume popup
```
| Files | What |
|---|---|
| `shell.qml` | start here: the bar's left / middle / right, which panel is open |
| `Theme.qml` | colors (from the wallpaper, `~/.cache/wal/colors.json`), font, bar height per screen |
| `NiriIpc.qml` | workspaces and focused window, from `niri msg` |
| `OpenPanels.qml` | which panel or menu is open, on all screens together |
| `PowerMenu`, `NetworkMenu`, `CalendarMenu`, `MediaCenter`, `NotificationCenter` | the panels |
| `Notif*.qml` | notifications; `NotifStore` is the single source |
| `Lock`, `LockSurface`, `LockKeys`, `Idle` | lock screen, its keyboard, dim / lock / sleep |
| `Keyboard`, `KeyGrid`, `PanelKeyboard` | on-screen keyboard; `PanelKeyboard.typing` = a panel's text field is in use |
| `TouchSheet`, `Controller`, `SkwdHotspot` | touch mode's sheet, gamepads, closing the wallpaper picker by touch |
| `SysStats`, `NetStatus`, `WeatherService`, `CavaService`, `VpnState`, `RecorderState`, `OsdState` | shared state: one poller for every screen |
| `Clock`, `Battery`, `Weather`, `Tray`, `Workspaces`, `WindowTitle` ... | bar widgets; they only show the shared state |

Helper programs: `home/scripts/quickshell/` and `home/scripts/input/`.

**Works in both desktops.** Quickshell and the scripts only ever speak `niri msg`. In Umbriel, `~/scripts/umbriel/bin/niri` comes
first in PATH and translates. Use `niri msg` in new code; a command it doesn't know fails with "not translated".

## Commands
`qs ipc call TARGET FUNCTION [ARGS]`. Gestures, key binds and scripts use the same ones.

| Call | Does |
|---|---|
| `shell reload` | reload the configuration (refused while locked) |
| `panels:SCREEN toggle NAME` | `power`, `network`, `notif`, `calendar`, `media`; SCREEN as in `niri msg outputs` |
| `osk toggle` / `open` / `close` | on-screen keyboard |
| `touch sheet` / `help` / `launcher` | action sheet, its controls page, app launcher with keyboard (touch mode on) |
| `lock lock` / `isLocked` / `preview` | lock screen; preview shows it without locking |
| `idle status` | what the dim / lock / sleep timers see |

`qs ipc show` lists everything. Exit code 0 doesn't prove a call worked: a wrong target only prints "Target not found".

## Adding a panel
1. **Copy `PowerMenu.qml`** (no text field) or `NetworkMenu.qml` (with one). Keep `targetScreen`, `isOpen`, `requestClose`, the Overlay
   layer, `keyboardFocus: None`, and give it its own namespace. Use `theme.barHeightFor(targetScreen)` so it sits above a touch-size bar.
2. **`shell.qml`**, five places, next to the same lines for `power`:
   - `readonly property bool homeOpen: openPanel === "home"`
   - `Timer { id: lingerHome; interval: 30000 }` (keeps it loaded for a moment after closing)
   - `onHomeOpenChanged: if (!homeOpen) lingerHome.restart()`
   - a `LazyLoader` like PowerMenu's, with `onRequestClose: wrapper.close("home")`
   - a bar button that calls `wrapper.toggle("home")`
3. It now closes on a click anywhere, on Esc, and when another panel opens. Test: `qs ipc call panels:SCREEN toggle home`.
4. Restart Quickshell once, because the file is new.

**Text field in a panel:** set `PanelKeyboard.typing = true` while it has focus and `false` when done or closed. That gives the panel the
keyboard and, in touch mode, brings up the on-screen one beside it. See `NetworkMenu.qml`.

**Data:** put polling or a long-running helper in a `pragma Singleton` file, not in the panel or widget; otherwise it runs once per screen.

## For touch
- Make targets at least 44 px. The bar grows by `theme.barScaleFor(screen)`; `theme.isTouch(screen.name)` = this screen is in touch mode.
- No hover-only features: a finger has no hover. The tray shows how to give both a tap and a long press.
- Long press by finger: `TapHandler`. `MouseArea.onPressAndHold` proved unreliable for touch.
- Several fingers at once: one `MultiPointTouchArea` for the whole surface (`KeyGrid.qml`).

## Traps
- **A panel that holds keyboard focus** makes niri use up the next click outside it. Hence the separate click catcher.
- **Surfaces on the same layer** stack in the order they appeared: the keyboard re-opens itself (`raise()`) to get above a new panel.
- **Setting `exclusiveZone`** switches `exclusionMode` back to Normal.
- **An `IpcHandler` function with the same name as a property** of its parent makes the whole target vanish, without an error.
- **Don't create a second `Theme {}`** in a panel: it misses touch mode's bar size. Use the shared `theme`.
- **Never reload while locked.** The screen stays locked without a password box. The code blocks it; keep it that way.
- **If Quickshell isn't running, nothing locks the screen.**
- Icons use `theme.fontMono` (JetBrainsMono Nerd Font); text uses `theme.fontMain`, which follows the *System Font* script.

## Trying changes
Edit `~/.config/quickshell/` directly: saving reloads it. Errors: run `quickshell` in a terminal (stop the running one first), or `qs log`.
Keep your changes across updates with `chezmoi re-add`. Undo a file: `chezmoi apply ~/.config/quickshell/FILE`.
