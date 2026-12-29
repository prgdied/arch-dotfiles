# Games

Everything the emulators need lives here, so backing up or syncing this folder
(or just `saves/`) covers every game.

| Folder | What goes in it |
|---|---|
| `roms/gb`, `gbc`, `gba`, `nds` | Pokedaisy (GB / GBC / GBA / DS) |
| `roms/n64`, `snes`, `nes`, `genesis`, `psp`, `dreamcast` | RetroArch |
| `roms/gc`, `roms/wii` | Dolphin (GameCube / Wii) |
| `saves/pokedaisy` | Pokedaisy battery saves (`game.gba.sav`) + automatic backups (newest 10) in `pokedaisy-backups/`. **Sync this with the phone.** |
| `saves/retroarch` | RetroArch saves, one folder per system |
| `saves/dolphin` | Dolphin memory cards (`GC`) and Wii saves (`Wii`) |
| `states/` | Save states (snapshots; they only work in the same emulator) |
| `bios/` | BIOS files RetroArch looks for |

## Which emulator plays what

- **Pokedaisy** (app menu, or `pokedaisy GAME.gba`): GB, GBC, GBA, DS. Its companion,
  HUD and quick menu work in every game. Escape / Guide opens its menu.
- **RetroArch**: N64 (Mupen64Plus-Next), SNES (Snes9x), NES (Mesen), Genesis / Master
  System / Game Gear / Sega CD (Genesis Plus GX), PSP (PPSSPP), Dreamcast (Flycast).
  Load Content → `~/Games/roms`. Screen overlays: Settings → On-Screen Display → Overlay.
- **Dolphin**: GameCube and Wii. It lists everything in `roms/gc` and `roms/wii`.

## Frame generation (Lossless Scaling)

The emulators can run with **Lossless Scaling frame generation**: on a 120 Hz+ screen, a game that
runs at 60 fps is shown at 120 fps (2x), which makes motion look much smoother. This uses
[lsfg-vk](https://lsfg-vk.dev), the Linux version of Lossless Scaling's frame generation.

**What you need:** Lossless Scaling, bought and installed through Steam (the Windows app; Steam
installs it fine on Linux). lsfg-vk loads its frame generation from there and finds it by itself in
the default Steam library. Without it, nothing happens and the emulators run as usual.

**How it's set up:**
- `~/.config/lsfg-vk/conf.toml` has a profile **"Emulators 2x"** that applies to `retroarch` and
  `dolphin-emu` (matched by program name), at 2x with flow scale 0.8 and performance mode.
- lsfg-vk only works with **Vulkan**, so RetroArch (`video_driver = "vulkan"`), Dolphin
  (`GFXBackend = Vulkan`) and the N64 core (ParaLLEl-RDP renderer) are set to Vulkan.
- **Configure lsfg-vk** in the app menu (`lsfg-vk-ui`) edits the config with a GUI; changes apply
  while the game runs.

**Changing it** (`~/.config/lsfg-vk/conf.toml`):

| Setting | What it does |
|---|---|
| `multiplier` | 2 = double the frame rate, 3 = triple… Match it to your screen: 60 fps x2 = 120 Hz, x4 = 240 Hz. |
| `flow_scale` | 0.25–1.0. Lower is lighter on the GPU (slightly less precise motion); 1.0 = best. |
| `performance_mode` | `true` = lighter model; `false` = best quality. |
| `active_in` | Program names the profile applies to. Add more, or remove one to turn it off. |

Add another game or emulator as a new block:

```toml
[[profile]]
name = "My game 3x"
active_in = [ "programname" ]   # the process name, e.g. from `ps -e`; for Windows games the .exe name
multiplier = 3
flow_scale = 1.0
performance_mode = false
pacing_mode = "vsync"
override_present_mode = true
preserve_swapchain_image_count = false
```

Check it after editing: `lsfg-vk-cli validate`. Installation health: `lsfg-vk-cli healthcheck`.

**Good to know:**
- On a **60 Hz screen**, frame generation only adds latency: remove the names from `active_in`
  there (or set `multiplier = 1`).
- It works best when the game runs at a **steady** frame rate; it can't fix stutter.
- Lossless Scaling in a different Steam library (another drive): set
  `dll = ".../steamapps/common/Lossless Scaling/Lossless.dll"` under `[global]`.
- Games that run on OpenGL (e.g. RetroArch set back to `gl`) are not affected.

## BIOS files (`bios/`)

None of the included systems require one. Optional:
- Dreamcast: `bios/dc/dc_boot.bin` and `dc_flash.bin` (Flycast runs most games without).
- PSP: PPSSPP's font/system files: RetroArch → Online Updater → Core System Files Downloader → PPSSPP.

## Moving a save between emulators

GBA / GB / DS battery saves are raw data: `game.sav` from another emulator works in
Pokedaisy as `saves/pokedaisy/game.gba.sav` (or `game.sav`). RetroArch calls the same
data `game.srm`. Save states don't move between emulators.

Update Pokedaisy: `~/scripts/games/install-pokedaisy.sh`
