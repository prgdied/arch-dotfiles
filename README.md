# Arch Linux + niri / Umbriel + quickshell

A complete Wayland desktop on Arch Linux: the [niri](https://github.com/YaLTeR/niri)
scrolling compositor and/or [Umbriel](https://docs.noctalia.dev/umbriel/) (same keys and look, plus
HDR, other layouts and scratchpads), a custom [quickshell](https://quickshell.org) bar and panels,
pywal colors that follow your wallpaper, and a one-shot installer.

## Install

1. Boot the [Arch ISO](https://archlinux.org/download/) in **UEFI** mode and connect to the
   internet (`iwctl` for Wi-Fi).
2. Run:
   ```sh
   pacman -Sy --noconfirm git
   git clone <this repo> /root/dotfiles
   bash /root/dotfiles/install/install.sh
   ```
3. Answer the questions (disk, root size, user, timezone). The installer:
   - **erases the chosen disk** and creates EFI (1 GiB) + root (default 64 GiB, plus a swap file: asks the size) + a
     separate **/home** on the rest, or [installs Arch again and keeps your files](#install-again-and-keep-your-files), or installs into a disk's **free space** next to Windows
     or another Linux (see [Dual boot](#dual-boot-next-to-windows-or-another-linux))
   - installs niri, Umbriel or both (default; answers file `DESKTOPS=both|niri|umbriel`)
   - installs the desktop (~5.5 GB) and the optional apps you pick (~11 GB if all): all, none, or
     by number from a list (office, creative, gaming, VMs, Docker, emulators, mic cleanup, Lossless Scaling…)
   - with the office apps: Obsidian opens a ready vault in `~/Documents/Notes` with a Home page, topics and plugins (Omnisearch,
     Homepage; [details](install/obsidian/README.md)). It asks once whether to trust it. Existing notes are left alone
   - puts help for use **without internet** on the PC: a *Start here* page, an *After installing* list and a few free Linux books in `~/Documents/Guides`,
     short examples for commands (`tldr tar`), and the whole Arch Wiki (launcher, scripts, **Arch Wiki**)
   - **snapshots** (default yes): the system's state is saved before every update, and
     [you can go back](#snapshots-go-back-after-a-bad-update) from the boot menu
   - optional **disk encryption** (LUKS2 on / and /home): asks for a disk password at every start, or unlocks by
     itself once Secure Boot is on (see below). Shows a recovery key at the end and leaves it in `~/DISK-ENCRYPTION.txt`
   - optional **Secure Boot** support, see [below](#secure-boot-and-disk-encryption)
   - detects your CPU microcode and GPU drivers (AMD / Intel / NVIDIA / VM)
   - sets up systemd-boot, NetworkManager, sddm, zram swap, and this dotfiles repo via
     [chezmoi](https://chezmoi.io)
4. Reboot and log in. With both desktops installed, click the session name at the bottom left of
   the login screen to choose; it remembers the last one.

### Firewall

The firewall (firewalld) is on from the start, and every network counts as public: nothing can connect to
your PC, while browsing, downloads and everything else you start yourself work as usual. At home, run this once:

    ~/scripts/firewall.sh home

It trusts the network you're on for SSH, Syncthing, KDE Connect, LocalSend, Sunshine and finding printers.
Until then those don't work. **SSH is the exception:** if you turned on SSH logins in the installer, it is open
on every network, so you can reach the PC from the first start (and run the command above over SSH). On a laptop,
limit it afterwards with `~/scripts/firewall.sh ssh home`: home network and Tailscale only.
Opening shared folders on a NAS or Windows PC works on any network if you type the address (`smb://ADDRESS` in Dolphin);
for them to show up by themselves, the network has to be marked as home. This PC shares no folders itself.
Tailscale is always allowed. `firewall.sh away` undoes it, `firewall.sh status` shows what is trusted.
Not covered: ports published by Docker containers (Docker opens those itself), and programs on your PC
connecting out. To open something else at home (a game server on port 25565, say):
`sudo firewall-cmd --permanent --zone=home --add-port=25565/tcp && sudo firewall-cmd --reload`

### Printing, fingerprint, remote access

- **Printers** need no setup if they are driverless (AirPrint / IPP Everywhere: most network and USB
  printers since about 2010): they show up in every print dialog. For others open **Print Settings**.
- **Fingerprint reader**: support is installed when a known one is found. Run `fprintd-enroll` once,
  then it unlocks the lock screen.
- **Tailscale** (optional group *remote*) reaches your machines from anywhere, and stays off until you
  sign in with `sudo tailscale up`. With that group the installer also asks whether to allow **SSH**
  logins (default no; answers file: `SSH=yes`).

### Streaming to a PC nobody is at (Sunshine)

To only watch another PC's stream on this one, pick the Moonlight group instead: no Sunshine, no extra questions.
With the streaming group (Sunshine) picked, the installer asks two more questions. Both are **off** by default:

- **Wake-on-LAN**: turn the PC on from another device (Moonlight: *Wake PC*). Needs a network cable
  and usually a BIOS setting (Wake-on-LAN / Power On By PCI-E on, ErP off). The wake signal only
  works inside your home network; from elsewhere, a device at home that is on has to send it.
- **Logging in after a restart**: Sunshine only runs once you're logged in, so Moonlight can't connect
  while the PC waits at its login screen. Pick one:
  1. *Nothing special* (default): log in at the PC first.
  2. *From another device, when you want to*: `ssh YOU@PC sudo remote-login` logs you in with the screen
     locked; then connect with Moonlight and type your password there (once, over SSH, also run
     `~/scripts/firewall.sh home`, or the firewall blocks Moonlight). Turns SSH logins on, so use a
     strong password. That one command needs no sudo password; nothing else changes.
     Turn it off: `sudo rm /usr/local/bin/remote-login /etc/sudoers.d/remote-login /etc/sddm.conf.d/99-remote-login.conf`
  3. *Always by itself*, then the lock screen.

     > **Security:** less safe than the other two. Your account is logged in and its programs are
     > running before anyone types a password, and for a moment at startup the screen isn't locked yet.
     > When the disk unlocks by itself, the lock screen is all that protects your files. Leave it off on
     > laptops and where people you don't trust can get to the PC.
     > Turn it off: `sudo rm /etc/sddm.conf.d/20-autologin.conf`

  Encrypted disk that asks for its password (no Secure Boot, or no TPM): the PC waits for it at every start, so it
  can't be started remotely.

Set a Sunshine username and password and pair your device once at the PC first.
(Answers file: `WOL=yes`, `AUTOLOGIN=ondemand` with `SSH=yes`, or `AUTOLOGIN=yes`.)

### Snapshots: go back after a bad update

Before and after every install, update or removal of packages, the system saves its state (Btrfs + snapper + snap-pac).

- **The PC doesn't start, or something broke:** in the boot menu pick **Go back to an earlier state**, type the number of a
  snapshot, done. It works with encryption and Secure Boot too. The spare **LTS kernel** in the same menu is often enough.
- **On the running system:** launcher, scripts, **Snapshots**, or `snapshots` in a terminal (`snapshots save "text"` makes one).
- Your files in `/home` are never part of it and never change. So this is **no backup** of your files: make those yourself.
- Going back can be undone: the state before it is kept as a snapshot.
- Programs, settings in `/etc` and system passwords go back. Logs, Docker data, VM disks and the package cache stay as they are.
- It keeps the last 20 (about 10 updates), fewer when less than 20% of root is free. Settings: `/etc/snapper/configs/root`.
- One file only: copy it out of `/.snapshots/NUMBER/snapshot/` as root.

Answer no (`SNAPSHOTS=no`) to get ext4 without snapshots. `/home` is ext4 either way.

### Install again and keep your files

When the installer finds a system it installed before on the disk, it offers **3) Install Arch again and keep your files**.
Only the old system is erased and set up fresh; `/home` stays, also next to Windows or Debian, also when it is encrypted
(you need the disk password or the recovery key).

- It lists what stays and what goes, including folders **outside /home** that look like yours (`/srv`, VM disks, Docker volumes).
- You can keep your desktop settings, or start with fresh ones; the old ones are then saved.
- `~/old-system-DATE` gets the old system's `/etc` and its list of programs. Wi-Fi networks carry over.
- Before anything is erased it checks that `/home` opens, is healthy and has room. While the old system is erased, `/home` is
  write-protected, the partition table isn't touched, and at the end it checks that every file is still there.
- **Still make a backup first.** Nothing protects against a failing disk.
- Choose the same username, or your files belong to somebody else.

Unattended: `INSTALL_MODE=home`. How it works: comments at the top of [`keep-home.sh`](install/keep-home.sh).

### Secure Boot and disk encryption

The USB stick itself only starts with **Secure Boot off**. The installed system works either way if you answer yes to
*Get it ready for Secure Boot?*

1. Turn Secure Boot off in the BIOS and install.
2. The first start shows a blue screen once: press a key within 10 seconds, then *Enroll MOK > Continue > Yes >*
   password `12345678` *> Reboot*. It approves a signing key made on this PC. It needs a keyboard.
3. Turn Secure Boot on in the BIOS whenever you like, or never. On a Surface: *Microsoft & 3rd party CA*.

`sudo secure-boot status` says what is on and what is missing; `sudo secure-boot enroll` brings the blue screen back.
Kernel updates are signed by themselves. Kernel modules from the AUR (DKMS) keep working.

> **Installed with encryption from an ISO made before 2026-12-31?** Its disk unlocks by itself without Secure Boot, so
> someone with the whole PC can read it. Reinstall, or make it ask for the disk password at every start:
> `sudo systemd-cryptenroll --wipe-slot=tpm2 PARTITION` (the encrypted root partition, see `lsblk -f`; keep your
> password and recovery key at hand).

**Encryption without Secure Boot is only safe with a password at every start.** A PC can also unlock the disk by itself
(TPM), but without Secure Boot it does that for whoever starts it, also from their own USB stick. So:

| | At every start | Whole PC stolen while it was off |
|---|---|---|
| Encrypted | disk password | files are safe |
| Encrypted + Secure Boot on + TPM | nothing to type | thief gets as far as the login screen |
| Encrypted, TPM without Secure Boot (`TPM_UNLOCK=yes`) | nothing to type | **files can be read** |

A BIOS update can make the TPM refuse once: type the disk password, then `sudo secure-boot tpm`.
How it works: comments at the top of [`secure-boot`](system/usr/local/bin/secure-boot).

### Dual boot (next to Windows or another Linux)

If the disk you pick isn't empty, the installer lists what is on it and asks: erase everything, keep
it and install next to it, or stop. A disk of its own is the simplest and safest. To share one, Arch needs
30+ GiB (60+ recommended) of **unallocated** space on it:

- **Another Linux on plain ext4** (the usual Debian, Ubuntu or Mint install): the installer can make the
  room itself. **Back up first**, shut that system down properly (no hibernation), plug in the charger, and
  pick how much it gives up. Its files stay, but a power cut while it shrinks can destroy them.
- **Linux that is encrypted, on LVM or btrfs:** make the room with GParted from a live USB. Space inside its
  LVM volume group or encrypted container doesn't count: it has to be unallocated on the disk. Disks with an
  old MBR (BIOS-mode) partition table can only be erased; the installer is UEFI only.
- **Windows:**
   - **Back up** anything important.
   - Get your **BitLocker recovery key** (account.microsoft.com/devices/recoverykey, or
     `manage-bde -protectors -get C:`). Most Windows 11 PCs encrypt the drive on their own, and
     turning Secure Boot off (needed to boot the ISO) or changing the boot order can make Windows
     ask for this key. Without it you're locked out of Windows.
   - Turn off **Fast Startup** (Control Panel → Power Options → Choose what the power buttons do).
   - Make room: **Disk Management** → right-click C: → **Shrink Volume** (30 GiB minimum,
     60+ recommended). Leave the new space *unallocated*.

Then boot the ISO, pick that disk and **2) Keep all of it**, read the warnings (only the ones for what's on
that disk), and confirm. (Answers file: `INSTALL_MODE=free`, or `shrink` with `SHRINK_GIB`.)

What it does: creates its partitions only inside the free space and never moves or formats an existing
partition; the only one it ever resizes is that ext4 one, after you chose it. Arch gets its own 1 GiB boot partition (XBOOTLDR; Windows' EFI
partition is often only 100 MB) and only adds systemd-boot to the existing EFI partition (mounted
at `/efi`); the other system's boot files, including the fallback `EFI/Boot/bootx64.efi`, are left
alone. At every start a menu offers **Arch Linux (hostname)** (default, after 5 s) plus:

- **Windows Boot Manager**, found by systemd-boot itself;
- another Linux's loader on the EFI partition, e.g. **Ubuntu (GRUB)**: the installer adds an
  entry for each one it finds (`EFI/<name>/shimx64.efi`, `grubx64.efi`, ...);
- another systemd-boot install's own entries, which the menu shows as they are.

With Windows on the disk the hardware clock is kept in local time like Windows does, so both
show the right time (two Linux systems both use UTC).

**With encryption and Secure Boot next to another Linux:** only Arch's own partitions are encrypted. The other system can't
get the TPM to open them; with the disk password it can (`sudo cryptsetup open PARTITION arch-home`, then mount it). Start the
other system once before turning Secure Boot on: its boot loader can raise a firmware security level, and Arch then asks for
the disk password again. If that happens later: type it, then `sudo secure-boot tpm`; it stays fixed.

Use a separate home folder per system: two versions of the same program sharing one set of settings break each other.
Share files instead (Syncthing, or open the other system's partition in the file manager).

If the PC boots straight into the other system (after a Windows update, a GRUB update in Debian or Ubuntu, or a firmware reset), choose
**Linux Boot Manager** (or **Arch Linux (shim)**, with Secure Boot support) in the PC's boot menu (often F12 / F11 / Esc at power-on) or move it to
the top of the BIOS boot order.

Offline ISO and running it in a VM (virt-manager settings, black screen and cursor
fixes): see [`install/VM.md`](install/VM.md).

Unattended installs: copy `install/answers.example.conf`, fill it in, then run
`bash install.sh answers.conf`.

## After installing

- **Wallpapers:** put images in `~/Pictures/Wallpapers/`, then press `Mod+T` to pick one
  (`Mod+Shift+T` for a random one). Colors follow the wallpaper; until then the desktop
  uses Gruvbox Dark.
- **An update broke something?** Pick the **LTS** kernel in the boot menu (it shows for a few seconds at every start), then
  update again, or go back a version with the packages kept in `/var/cache/pacman/pkg`.
- **Lock screen and login screen:** black until you pick a picture with rofi > Scripts > *Lock Screen Image*. The same
  script changes the message after a wrong password.
- **Monitors:** niri detects them automatically. To pin modes or scaling, add `output`
  blocks to `~/.config/niri/config.kdl` (`niri msg outputs` lists names and modes).
  Umbriel: `[output.NAME]` blocks in `~/.config/umbriel/config.toml` (`umbriel outputs`).
- **Touch, on-screen keyboard and controller:** see [TOUCH-AND-CONTROLLER.md](TOUCH-AND-CONTROLLER.md)
  (gestures, the action sheet, every controller button, settings).
- **Tablets, Home Assistant panels, voice:** [TABLET.md](TABLET.md). Read it before installing on a tablet.
- **Changing the bar and panels:** [QUICKSHELL.md](QUICKSHELL.md)
- **Font:** rofi > Scripts > *System Font* changes it in the bar and panels, lock screen, rofi, terminal,
  Dolphin and other Qt apps. Firefox and other GTK apps keep their own font.
- **Packages:** everything it installs, official repos vs AUR, in [PACKAGES.md](PACKAGES.md)
- **Updating:** rofi **Update** updates the system and then (asks first) pulls the latest dotfiles
  from this repo with `chezmoi update`; chezmoi asks before overwriting a file you changed
  yourself. Your own edits: change files in place, then `chezmoi re-add`. Installed from an ISO
  made before 2026-12-03? Point it here once: `chezmoi git -- remote set-url origin <this repo's URL>`.

## Package lists

`install/packages/`: `base`, `desktop` and `desktop-aur` are always installed;
`desktop-niri` and `desktop-umbriel` depending on the desktop you pick;
`apps` and `apps-aur` are optional and grouped: each `## id: description` line starts a group the
installer lists by number (Enter = all, n = none, or the numbers you want; the part in brackets is
shown dimmed next to the name; answers file `APPS=all|none|id,id,...`).
Add your own group by adding such a header and its packages. AUR packages are built with
[yay](https://github.com/Jguer/yay).

## License

[MIT](LICENSE). Not covered: the visualizer effects in `home/private_dot_config/cava/shaders/`, which belong to
their own authors (see the notes in those files), and the programs the installer downloads.
