# Using this on a touchscreen tablet

For a tablet like a Surface Go 2, on its own or as a Home Assistant panel. Everyday touch controls are in
[TOUCH-AND-CONTROLLER.md](TOUCH-AND-CONTROLLER.md), how the bar and panels are built in [QUICKSHELL.md](QUICKSHELL.md).

**What has been tried:** touch mode, gestures and both on-screen keyboards on a Surface Pro 4 and a touchscreen
laptop. The ISOs are tested in virtual machines. **Not tried: a Surface Go 2, and anything in the Home Assistant
and voice sections**; those are starting points, not finished features.

## Before installing
- **Bring a keyboard.** The installer is a text program with no on-screen keyboard. Type Cover or USB (the Go 2
  has one USB-C port, so a hub helps: USB stick + keyboard).
- **Back up first.** If a system is on the disk, the installer asks: erase it, or keep it and install next to it. A plain
  Debian or Ubuntu can be shrunk right there (charger in!). To keep Windows, read *Dual boot* in the
  [README](README.md) and save the BitLocker recovery key.
- **Secure Boot off** (it can go back on after installing, see the [README](README.md)): hold Volume Up while pressing Power for the Surface's firmware settings. Boot from USB:
  hold Volume Down while pressing Power.
- **Offline or online ISO?** Both give the same desktop. The offline one needs no network and is much faster.
- **Umbriel by touch:** a plain Umbriel can't scroll its overview by finger
  ([issue](https://github.com/noctalia-dev/umbriel/issues/1435)). Installs with the `touch` group get a version with a fix. When an
  Umbriel update replaces it, rofi > Scripts > *Update* offers to rebuild it (slow on a small tablet), or run
  `~/scripts/umbriel/touch-fix/umbriel-touch.sh install`. Once Umbriel has a fix itself, it keeps the official version.

## Installing: choices that matter on a tablet
1. **App group `touch`** (gestures). It is included in "all"; include it if you pick groups by number.
2. **Automatic login.** The login screen (SDDM) has **no on-screen keyboard**; the lock screen does. Without a keyboard
   attached you can only get in with automatic login, which then goes straight to the lock screen. The installer only asks
   about it when the streaming group is picked, so start it like this:
   ```sh
   AUTOLOGIN=yes install-arch
   ```
   The account is then logged in and its programs run before a password is typed.
   Already installed? Create `/etc/sddm.conf.d/20-autologin.conf`:
   ```ini
   [Autologin]
   User=YOUR_USERNAME
   Session=umbriel
   ```
   (or `Session=niri`)
3. **Disk encryption** asks for a password at every start, and there is no on-screen keyboard at that point. It only unlocks by
   itself with Secure Boot on (say yes to *Get it ready for Secure Boot?*), or less safely with `TPM_UNLOCK=yes`. After a
   firmware update it can ask once: keep a keyboard around. Not tried on a real tablet yet.
4. **Kernel.** Surface Go models get the normal kernel; per the linux-surface project, their touchscreen and pen don't need
   the special one. Surface Pro 4 and later: online ISO, which adds the linux-surface kernel. Cameras may not work:
   check the [linux-surface wiki](https://github.com/linux-surface/linux-surface/wiki/Supported-Devices-and-Features).

## First start
- Unlock with the on-screen keyboard on the lock screen.
- **Turn touch mode on**: rofi > Scripts > *Touch Mode*, or `~/scripts/touch-mode.sh on`. On at every login:
  `~/scripts/touch-mode.sh autostart on`.
- You get a bigger bar, a ☰ handle top right, swipes, and a 3-finger tap for the keyboard.
- Wi-Fi: tap the network icon in the bar. The keyboard comes up for the password.
- **Firewall:** it starts out blocking everything that connects *to* the tablet. Browsing, Home Assistant in the browser
  and updates are not affected. For KDE Connect, Syncthing, LocalSend, finding printers or SSH, connect to your home Wi-Fi
  and run `~/scripts/firewall.sh home` once. SSH is already open if you chose SSH logins in the installer; to allow it at
  home only: `~/scripts/firewall.sh ssh home`.
- Text too small or too big: set the screen's scale. Umbriel: `[output.NAME]` in `~/.config/umbriel/config.toml` (names:
  `umbriel outputs`). niri: an `output` block in `~/.config/niri/config.kdl` (`niri msg outputs`).
- **The screen turns with the tablet** while touch mode is on, in niri and Umbriel, if it has a rotation sensor. Keep it still:
  `~/scripts/touch-mode.sh set AUTOROTATE off`. Tested in virtual machines with a simulated sensor, not yet on a real tablet.

### Useful settings
| Command | Does |
|---|---|
| `~/scripts/touch-mode.sh options` | all touch settings in a menu |
| `~/scripts/touch-mode.sh set BAR_SCALE 2` | bigger bar (1, 1.5, 2) |
| `~/scripts/touch-mode.sh set OSK_SIZE full` | phone-style keyboard (small, large, full) |
| `~/scripts/touch-mode.sh set OSK_RESERVE on` | keyboard pushes windows up instead of covering them |
| `~/scripts/touch-mode.sh set AUTOROTATE off` | screen stays in its normal position |
| `~/scripts/touch-mode.sh set EDGE wide` | easier edge swipes |
| `~/scripts/touch-mode.sh binds` | change what a gesture does, including your own command |

### Sleep and lock
**Power button:** a short press sleeps and locks, another press wakes it. Holding it for a long time forces it off (that is the
tablet's own firmware). Not tried on a real tablet yet. Change it in `/etc/systemd/logind.conf.d/10-power-key.conf`.

Nothing touched: dims after 4:30, locks after 5 minutes, screen off after 7, and **anything with a battery suspends after 12**.
A wall panel must not do that:
```sh
~/scripts/quickshell/caffeine.sh on      # remembered after a restart; "off" undoes it
```
That is the *Caffeine* switch in the power menu. It turns off all four steps. For finer control change the times at the top of
`Idle.qml` (for example: keep the screen-off step, drop lock and suspend).

## How touch works
```
touchscreen -> lisgd (swipes) + touchtap.py (taps)  -> binds.py -> niri/Umbriel action, or a panel, or your command
on-screen keyboard (Keyboard.qml, KeyGrid.qml)      -> inputd.py -> virtual keyboard (uinput) -> any app
```
| File | Role |
|---|---|
| `home/scripts/executable_touch-mode.sh` | on/off, settings, starts the gesture programs |
| `home/scripts/input/executable_binds.py` | every gesture and what it does |
| `home/scripts/input/executable_touchtap.py` | multi-finger taps (lisgd has none) |
| `home/scripts/input/executable_autorotate.py` | turns the screen with the device (iio-sensor-proxy) |
| `home/scripts/input/executable_inputd.py` | types for the on-screen keyboard |
| `home/private_dot_config/quickshell/TouchSheet.qml` | the ☰ action sheet |
| `home/private_dot_config/quickshell/Keyboard.qml`, `KeyGrid.qml` | the keyboard, its keys and layout |
| `home/private_dot_config/quickshell/LockKeys.qml` | the lock screen's keyboard |

- Your settings: `~/.config/touch-mode/config` and `~/.config/touch-mode/binds`. Neither is in the repo, so updates keep them.
- Log: `$XDG_RUNTIME_DIR/touch-mode/lisgd.log` shows each one-finger swipe and where it started. Use it to tune `EDGE`.
- Swipes that break up or fire twice: record the raw touches with `python-evdev` first. On the Surface Pro 4 the
  screen's own driver (iptsd) dropped fingers for 20-50 ms; the installer fixes that model only.
- One finger on the screen always goes to the app too. Only the edge zones and 2+ fingers are gestures.

## Home Assistant on the tablet
Two ways, which also work together.

**1. The dashboard in a full-screen browser** (quickest). Firefox is installed:
```sh
firefox --kiosk https://YOUR-HOME-ASSISTANT/your-dashboard
```
Start it at login: Umbriel, a line in the `autostart` list in `config.toml`; niri, `spawn-at-startup` in `config.kdl`.
- Closing it: ☰ > Close. The bar stays reachable by leaving fullscreen (3 fingers up).
- An own, unsigned Firefox add-on works in Arch's normal Firefox (no beta or developer edition) when it is installed for the
  whole system: put it at `/usr/lib/firefox/browser/extensions/ADD-ON-ID.xpi` and add
  `defaultPref("extensions.autoDisableScopes", 0);` to `/usr/lib/firefox/arch-desktop.cfg`. Tested with Firefox 162;
  the add-ons page itself still refuses unsigned files.
- Give the tablet its own Home Assistant user without admin rights: whoever holds the tablet has that login.
- Home Assistant's top bar and sidebar can be hidden with community add-ons such as *kiosk-mode* (HACS).

**2. Native controls in Quickshell**, in this desktop's own style: a panel or bar button with your lights, music, timers.
[QUICKSHELL.md](QUICKSHELL.md) shows how to add one. Suggested shape:
- One singleton (like `WeatherService.qml`) holds the state; panels and buttons only show it.
- Live state: Home Assistant's WebSocket API (`/api/websocket`, `subscribe_entities`) from a small Python helper that prints
  JSON lines, read with a `Process` + `SplitParser`. `Controller.qml` + `padd.py` work exactly like this.
- Actions: `POST /api/services/<domain>/<service>`.
- **Keep the access token out of the repo** (say `~/.config/ha-panel/token`, mode 600), and don't pass it on a command line,
  where other programs can read it.
- The tablet connects out to Home Assistant, so the firewall is not in the way. If Home Assistant has to connect **to** the
  tablet (SSH commands, a voice satellite, a browser add-on with its own web server), mark your Wi-Fi as home, and open any
  extra port: `sudo firewall-cmd --permanent --zone=home --add-port=PORT/tcp && sudo firewall-cmd --reload`
- Gestures can call Home Assistant too: `touch-mode.sh binds`, pick a gesture, **c** for a custom command.

## Voice
Nothing for voice is built in yet. Home Assistant's **Assist** has separate parts, which can run on different machines:

| Part | Options |
|---|---|
| Hears you (the tablet) | the Assist button in the browser (needs **https**, or browsers block the microphone); or [Linux Voice Assistant](https://github.com/OHF-Voice/linux-voice-assistant), which makes a Linux device a voice satellite with a wake word. It replaced wyoming-satellite and is still labelled experimental |
| Speech to text | Whisper (any sentence; slower) or Speech-to-Phrase (only known commands; very fast on weak machines) |
| Understands | Home Assistant's own sentences (instant), or a local LLM through its [llama.cpp](https://www.home-assistant.io/integrations/llama_cpp) or [Ollama](https://www.home-assistant.io/integrations/ollama) integration |
| Speaks | Piper |

- Run Whisper and the LLM on a server or gaming PC, not on the tablet: a Surface Go 2 only has to listen and play sound.
- Turn on *prefer handling commands locally* in the Assist pipeline, so "lights off" doesn't wait for the LLM.
- The LLM can only control what you expose to Assist. Expose few things at first, and think twice about locks and doors.
- Test the microphone alone first: `pw-record test.wav`, then `pw-play test.wav`.
- The bar's push-to-talk button could run a pipeline through the WebSocket command `assist_pipeline/run`.

## Problems
| Problem | Try |
|---|---|
| Screen doesn't turn | `monitor-sensor --accel` shows what the sensor says while you turn it ("No accelerometer": Linux doesn't see one). Log: `$XDG_RUNTIME_DIR/touch-mode/rotate.log` |
| Screen turns the wrong way | the sensor is mounted differently and needs a `hwdb` entry (`ACCEL_MOUNT_MATRIX`, see `/usr/lib/udev/hwdb.d/60-sensor.hwdb`) |
| Another device can't reach the tablet (KDE Connect, SSH, voice satellite) | the firewall: `~/scripts/firewall.sh status`, then `home` on your own Wi-Fi |
| No swipes | is `lisgd` installed and touch mode on? `~/scripts/touch-mode.sh status`, then `refresh` |
| On-screen keyboard shows but types nothing | your user needs access to `/dev/uinput` (`/etc/udev/rules.d/60-uinput-user.rules`, written by the installer); restart |
| A changed or new panel doesn't appear | `qs ipc call shell reload`; after adding a **new** `.qml` file, restart Quickshell |
| Bar missing | run `quickshell` in a terminal and read the error |
| Stuck at the login screen without a keyboard | set up automatic login (above) with a USB keyboard |
