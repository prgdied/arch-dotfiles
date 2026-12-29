# Running the installer ISO in a VM (virt-manager / libvirt)

niri and Umbriel need a 3D-capable GPU. In a VM that means virtio-gpu with OpenGL (virgl); without
it you get a **black screen after logging in**.

## Build the ISO

```sh
install/build-offline-repo.sh ~/offline-repo           # every package, prebuilt (~3.6 GB)
sudo install/build-iso.sh ~/offline-repo ~/iso          # -> arch-desktop-offline-DATE-x86_64.iso (~5 GB)
sudo install/build-iso.sh online ~/iso                  # -> arch-desktop-online-DATE-x86_64.iso (~1.5 GB)
sudo install/build-iso.sh both ~/offline-repo ~/iso     # both from one build
```

The offline ISO installs with no network at all. The online ISO is the same live system
without the package repo: it installs from the Arch mirrors and the AUR, so connect first
(Ethernet, or `iwctl` for Wi-Fi). Neither downloads anything from GitHub. The build reuses the date in the file name: if an ISO
from earlier the same day is attached to a VM, libvirt owns it, so delete it first.

## Quick way: make-vm.sh

Creates the VM with every setting below already right, boots the ISO and opens its window:

```sh
install/make-vm.sh archvm ~/iso/arch-desktop-offline-DATE-x86_64.iso
install/make-vm.sh archvm ISO --disk 64 --ram 8 --cpus 4 \
    --share /path/to/backups:backups --outbox ~/VMs/outbox     # read-only share + outbox
install/make-vm.sh --eject archvm                              # after install-arch finishes
```

Options: `--disk GB`, `--ram GB`, `--cpus N`, `--pool NAME` (libvirt storage pool, default
`default`), `--share DIR[:TAG]` (read-only, repeatable), `--outbox DIR`, `--no-net`, `--no-open`.
It picks the GPU your screens run on for 3D. The manual steps follow, for virt-manager.

## Create the VM

1. **File → New Virtual Machine → Local install media**, pick the ISO. If the OS isn't
   detected, untick auto-detect and choose **Arch Linux**.
2. **Memory / CPUs:** 8 GB and 4–6 CPUs are comfortable (4 GB / 2 CPUs minimum).
3. **Disk:** 40 GB or more.
4. Tick **Customize configuration before install**, then:

| Setting | Value | Why |
|---|---|---|
| Overview → Firmware | **UEFI** (`OVMF_CODE…`; the secboot variant also works) | the installer is UEFI-only |
| Video → Model | **Virtio**, tick **3D acceleration** | niri needs OpenGL |
| Video → XML tab | make sure it does **not** say `device='virtio-vga'` | see below |
| Display Spice → Listen type | **None**, tick **OpenGL** | required for 3D |
| Display Spice → XML | add `<mouse mode='server'/>` inside `<graphics>` | fixes the "X" cursor |
| Tablet (USB) | **remove** | fixes the "X" cursor |
| NIC | optional | the install is offline |

### The two gotchas

**Black screen after login.** virt-manager sometimes leaves `device='virtio-vga'` on the
video model, which silently disables 3D even with the box ticked. With the VM off, the
Video XML should read:

```xml
<model type='virtio' heads='1' primary='yes'>
  <acceleration accel3d='yes'/>
</model>
```

(libvirt fills in `device='virtio-vga-gl'` itself.)

**Cursor shows as an "X".** With an OpenGL display, virt-manager's viewer can't draw the
guest's cursor. Server mouse mode + no USB tablet makes the guest draw its own: click into
the VM to capture the mouse, press **Ctrl+Alt** to release it.

## Install

1. Boot the VM. At the root prompt run **`install-arch`**.
2. Answer: disk (the VM's virtual disk), root size, /home size (Enter = rest), hostname,
   username, password, timezone, locale, keymap, optional apps (Enter = all, n = none, or the
   numbers of the groups you want), then type the disk name to confirm. An offline install takes about 1–2 minutes.
3. **Eject the ISO before rebooting** (VM details → SATA CDROM → Disconnect), or the
   installer boots again. If it does, it notices the installed system: run
   **`boot-installed`** to start it.
4. Log in at the login screen (session name at the bottom left: niri or Umbriel).

## Moving files in and out (keeping the VM isolated)

A VM only reaches what you give it. The setup used for testing backups: the VM gets a
**read-only** view of one host folder (it can look but never change or delete anything) and
**one writable "outbox"** folder, which is the only place files cross in either direction.

### 1. Turn on shared memory (once per VM)

virtiofs needs it. With the VM shut down: **Memory → tick "Enable shared memory"**.
(XML: `<memoryBacking><source type="memfd"/><access mode="shared"/></memoryBacking>`.)

### 2. Add the shared folders

VM shut down, **Add Hardware → Filesystem**, once per folder:

| Field | Read-only share | Outbox |
|---|---|---|
| Driver | virtiofs | virtiofs |
| Source path | the host folder, e.g. `/mnt/backups/restic` | an empty host folder, e.g. `~/VMs/outbox` (create it first) |
| Target path | a tag, e.g. `backups` | `outbox` |
| Export filesystem as readonly mount | **ticked** | not ticked |

The target is only a name the guest uses to find the share. The XML for the read-only one:

```xml
<filesystem type="mount" accessmode="passthrough">
  <driver type="virtiofs"/>
  <source dir="/mnt/backups/restic"/>
  <target dir="backups"/>
  <readonly/>
</filesystem>
```

### 3. Mount them inside the VM

```sh
sudo mkdir -p /mnt/backups /mnt/outbox
sudo mount -t virtiofs backups /mnt/backups
sudo mount -t virtiofs outbox /mnt/outbox
```

These last until the VM reboots. To mount them at every boot, add to the VM's `/etc/fstab`:

```
backups  /mnt/backups  virtiofs  ro,nofail  0 0
outbox   /mnt/outbox   virtiofs  nofail     0 0
```

### 4. Moving things

- **Into the VM:** put the file in the outbox folder on the host; it appears in
  `/mnt/outbox` right away. Anything in the read-only share is readable directly.
- **Out of the VM:** save or copy it to `/mnt/outbox`; it appears in the host folder.
  Command output works too: `some-command > /mnt/outbox/result.txt`.
- **Text instead of a file:** copy as usual in the VM, then `wl-paste > /mnt/outbox/clip.txt`;
  on the host `wl-copy < ~/VMs/outbox/clip.txt`. (The shared clipboard doesn't work under
  niri: spice-vdagent's clipboard is X11-only.)

### 5. Network on or off

libvirt's default NAT network lets the VM reach your whole LAN. Cut or restore the link any
time, even while the VM runs (MAC from `virsh -c qemu:///system domiflist VM`):

```sh
virsh -c qemu:///system domif-setlink VM 52:54:00:xx:xx:xx down   # or up
```

Removing the NIC in virt-manager makes it permanent.

### Example: opening a restic backup in the VM

With the repo shared read-only as `backups`, restic must not try to write its lock file:

```sh
sudo pacman -S restic fuse3            # if not installed
restic -r /mnt/backups --no-lock snapshots
mkdir -p ~/backup-browse && restic -r /mnt/backups --no-lock mount ~/backup-browse
```

Then browse `~/backup-browse/snapshots/latest/` in a file manager. Nothing is copied until
a file is opened.

### Other VM devices

- **Window resizing:** goes through the `spice-vdagent` channel. Keep it, or the VM stops
  resizing to fit the virt-manager window.
