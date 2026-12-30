# scripts

Deployed to `~/scripts` by chezmoi (this README stays in the repo only).

| Path | What it is |
|---|---|
| `window-placement.py` | niri helper: new windows follow their app's splash/launcher window; Steam toast + friends-list placement ([details below](#window-placementpy)) |
| `touch-mode.sh` | touch mode on/off, options menu, gesture/controller bind editor |
| `touch-screenshot.sh` | tap/drag screenshot for touch and controller |
| `sunshine-prep.sh` | Sunshine stream start/end hook (wake outputs, hold off idle lock) + `wake-watch` so streaming works with idle screens off ([details below](#sunshine-prepsh)) |
| `sddm-sync-background.sh` | copy the lock screen's picture into the SDDM theme (rofi *Lock Screen Image* runs it) |
| `keyring-unlock.py` | unlock the running GNOME Keyring's login collection from stdin |
| `rofi-contrast.py` | readable text colour for rofi's selected row, whatever the wallpaper |
| `waydroid-controller` | re-announce the 8BitDo dongle so Waydroid sees it |
| `quickshell/` | helpers called by the Quickshell bar (lock, wallpaper picker, recorder, mic mute …) |
| `rofi/` | entries shown in the rofi scripts menu (e.g. **Screen Recorder**, **Calculator**, **Update**) |
| (rofi modi) | clipboard / notes / scripts-menu helpers live in `~/.config/rofi/scripts/`, not here |
| `input/` | touch / controller input daemons (`inputd.py`, `padd.py`, `binds.py`, `touchtap.py`) |
| `games/` | emulator / game installers |

---

## window-placement.py

A small Python script that watches niri and fixes where some windows open.
niri starts it at login (`spawn-sh-at-startup` in `.niri-templates/niri.kdl`).

### Why it exists

niri opens every new window on the **focused** monitor, at the moment the window
appears. That goes wrong when:

- **An app shows a loading window first** (Discord, GIMP, Krita …). You start it on
  monitor 2, go back to monitor 1 while it loads, and the real window opens on
  monitor 1.
- **A Steam window gets its title late.** niri's window rules only look at a window
  when it opens. Steam (an X11 app, via xwayland-satellite) sometimes names its
  friends list and notification toasts a moment later, so the rules miss them.

### What it does

**1. New windows follow their app.** When a window opens, the script looks for a
window of the same app that

- opened in the last **20 s** and is still open, or
- closed in the last **10 s** (a splash screen handing over to the main window).

If that window is on a different workspace, the new one is moved there (monitor
first, then workspace) and focus goes back to the window you were using. It works in
either direction: wherever the app was launched is where its windows go.

"Same app" means:

- **Native Wayland apps:** the same running process. A splash and its main window
  share one; a second terminal or an earlier, closed copy of the app don't.
- **X11 apps (Steam, games through Proton …):** all of them report
  xwayland-satellite's process id, so only the app-id can be compared.

**2. Steam late titles** (only when niri's own rules missed them):

| Window title | Result |
|---|---|
| `Friends List` | floating, centered |
| `notificationtoasts_N_desktop` | floating, bottom-right above the bar; focus handed back |

The matching niri rules in `niri.kdl` do the same at open time without a visible
jump. The script is only the fallback.

### How it works

```
niri msg -j event-stream ──► window-placement.py ──► niri msg action …
  (one JSON line per event)    (keeps a little state)   (only when moving something)
```

- It reads niri's event stream: window opened/changed/closed, focus changed,
  workspaces changed. There's no polling or timer. Between events it sleeps.
- It remembers open windows (app-id, process, workspace), windows closed in the last
  few seconds, and your recent focus history.
- Once it has moved a window it records the new location right away, because some apps
  open two windows at the same instant (GIMP: main window + Welcome dialog).
- A window that has no app-id when it opens gets up to 5 s for one to appear.

### Processes and cost

| Process | Lifetime | Cost |
|---|---|---|
| `python3 ~/scripts/window-placement.py` | whole session | ~15 MB RAM, ~0 CPU |
| `niri msg -j event-stream` (its child) | whole session | ~16 MB RAM, ~0 CPU |
| `niri msg action …` | milliseconds, only when acting | — |

Needs only `python3` and `niri` (no extra Python packages).

### Settings (top of the file)

| Name | Default | Meaning |
|---|---|---|
| `FOLLOW_S` | 20 | how recently the app's other (open) window must have opened |
| `CLOSED_S` | 10 | how long a closed window (splash) still counts |
| `APPID_WAIT_S` | 5 | how long to wait for a new window's app-id |
| `MARGIN`, `BAR` | 12, 26 | Steam toast gap and Quickshell bar height (px) |

### Known limits

- Apps that keep every window in one process (Firefox): a second window opened on
  purpose on another monitor within 20 s of the first gets moved to the first one's
  workspace.
- An app with no loading/launcher window still opens wherever focus is when its window
  appears (the script has nothing to follow).
- It doesn't log anything. Run it from a terminal to watch it, or add prints.

### Managing it

```sh
pgrep -af window-placement                 # running?
pkill -f window-placement.py               # stop (niri's window rules still apply)
setsid -f ~/scripts/window-placement.py    # start again without logging out
```

## sunshine-prep.sh

Desktop-only helper for Sunshine (Moonlight/Artemis streaming from the HDMI-A-1 dummy plug).
Background: `docs/sunshine-moonlight.md`.

### Modes

| Command | Run by | What it does |
|---|---|---|
| `sunshine-prep.sh do` | Sunshine (`global_prep_cmd` in `~/.config/sunshine/sunshine.conf`) when a stream starts | wakes the screens, switches the dummy plug to the resolution/refresh the client asked for (a real mode, else a custom mode at the phone's exact shape; portrait also gets OUTPUT_SCALE_PORTRAIT), holds off idle dim/lock/screen-off while a client is connected, tells `touch-mode.sh` a stream is on |
| `sunshine-prep.sh undo` | Sunshine when the app session is quit | stops the client watcher, releases the idle hold, puts the dummy back to its previous mode |
| `sunshine-prep.sh rotate [portrait\|landscape]` | you, via rofi **Rotate Desktop** (Scripts tab) | turns the dummy plug upright for a phone held in portrait (custom mode at the phone's shape + portrait scale), or back; no argument = the other way. Mid-stream: quit the session and reconnect after it |
| `sunshine-prep.sh wake-watch` | niri at login (`spawn-sh-at-startup`, next to Sunshine) | wakes the screens when Sunshine can't find the dummy plug (see below) |

### wake-watch: streaming with the monitors off

Quickshell's idle (`Idle.qml`) turns the screens off with `niri msg action power-off-monitors`,
which turns the dummy plug off too. Sunshine looks for its screen **before** it runs `do`, so a
connect then fails with `Couldn't find monitor [0]` / `Fatal: Unable to find display or encoder`
and `do` never gets the chance to wake anything.

`wake-watch` follows `~/.config/sunshine/sunshine.log` (`tail -F`, so it survives Sunshine
restarting and rotating the log) and runs `niri msg action power-on-monitors` when that error
appears, at most once per 10 s. The first connect after the screens went idle may fail; retry
and it connects (often the first one works, since Sunshine tries several encoders in a row and a
later one finds the screen).

Known limits:
- niri can only turn **all** screens on/off at once (no per-output DPMS), so monitors that are
  plugged in and asleep light up too. Monitors switched off at the power button stay dark.
- One instance at a time (`flock` on `$XDG_RUNTIME_DIR/sunshine-wake-watch.lock`); a second
  start exits quietly.
- Starts only when `~/.config/sunshine/sunshine.conf` exists and `sunshine` is installed, so it
  does nothing on the laptop.

Managing it:
- Log: `journalctl --user -g sunshine-prep` (one line per wake).
- Running? `pgrep -af 'sunshine-prep.sh wake-watch'`
- Start by hand: `niri msg action spawn-sh -- "exec ~/scripts/sunshine-prep.sh wake-watch"`
