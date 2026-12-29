# For Claude and other coding assistants

An Arch Linux desktop: installer, ISO builder and dotfiles (niri and/or Umbriel, Quickshell bar and panels, touch mode).

**Read first:** [README.md](README.md) (install), [TABLET.md](TABLET.md) (touchscreens, Home Assistant, voice), [QUICKSHELL.md](QUICKSHELL.md)
(bar and panels, how to add one), [TOUCH-AND-CONTROLLER.md](TOUCH-AND-CONTROLLER.md) (user guide). Script details: `home/scripts/README.md`.

## Layout
| Path | What |
|---|---|
| `home/` | [chezmoi](https://chezmoi.io) source for the user's home folder |
| `system/` | files for `/etc`, `/usr`; copied by the installer only, not by chezmoi |
| `install/` | `install.sh`, `build-iso.sh`, `build-offline-repo.sh`, package lists in `packages/` |

Chezmoi names: `private_dot_config/quickshell/shell.qml` is `~/.config/quickshell/shell.qml`; `executable_x.sh` is `x.sh`, executable; `create_` files are
written once and then belong to the user; `.tmpl` files are templates (edit the template, not the result); `run_onchange_` scripts run on apply.

## Rules
- On an installed system the live files in `~` are what runs. Look at `chezmoi diff` before `chezmoi apply`: apply overwrites live edits.
- Personal things (tokens, addresses, monitor names) belong in files outside this repo. It is public.
- Quickshell and scripts must work in both desktops: call `niri msg`, never `umbriel` directly.
- niri's config is built from `home/.niri-templates/niri.kdl`. Check: `niri validate`, `umbriel config validate -c ~/.config/umbriel/config.toml`.
- Don't reload or restart Quickshell while the screen is locked.
- `install.sh` erases disks. Never run it outside the live ISO or a virtual machine.
- Touch hardware differs. Measure (`python-evdev`, `lisgd.log`) before changing thresholds, and ask the user to try it on the real screen.

## Not built yet
Home Assistant panels, voice, automatic screen rotation, an on-screen keyboard on the login screen. TABLET.md has suggestions, not tested code.

This repository is generated from a private one, so pull requests can't be merged directly; describe the change in an issue, or work in a fork.
