#!/usr/bin/env bash
# Create a libvirt VM set up for this niri desktop (see VM.md for what each setting is for):
# UEFI, virtio GPU with 3D (OpenGL), SPICE without the "X" cursor problem (server mouse,
# no USB tablet), auto-resize + guest agent channels, and optional virtiofs shares.
#
#   make-vm.sh NAME ISO [options]      create the VM, boot it from ISO, open its window
#   make-vm.sh --eject NAME            take the ISO out after installing (boots from disk)
#
# Options:
#   --disk GB         disk size (default 64)          --ram GB     memory (default 8)
#   --cpus N          virtual CPUs (default 4)        --pool NAME  libvirt storage pool for the disk (default: default)
#   --share DIR[:TAG] host folder, READ-ONLY in the VM (TAG defaults to the folder name); repeatable
#   --outbox DIR      host folder, writable in the VM (tag "outbox")
#   --no-net          no network card (isolated VM)
#   --tpm             emulated TPM 2.0 (swtpm), e.g. to test encrypted installs with TPM unlock
#   --no-open         don't open the virt-manager window
# In the VM:  sudo mount -t virtiofs TAG /mnt/TAG
set -euo pipefail
export LIBVIRT_DEFAULT_URI=${LIBVIRT_DEFAULT_URI:-qemu:///system}
die() { printf '\e[1;31merror:\e[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\e[1;34m==>\e[0m %s\n' "$*"; }

if [[ "${1:-}" == --eject ]]; then
    name=${2:?usage: make-vm.sh --eject NAME}
    cd=$(virsh domblklist "$name" --details | awk '$2=="cdrom" && !f {print $3; f=1}')
    [[ -n "$cd" ]] || die "$name has no CD-ROM drive"
    virsh change-media "$name" "$cd" --eject --config >/dev/null
    virsh domstate "$name" | grep -q running && virsh change-media "$name" "$cd" --eject --live >/dev/null 2>&1 || true
    info "ISO ejected from $name; it boots from its disk from now on."
    exit 0
fi

[[ $# -ge 2 ]] || { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
name=$1; iso=$(realpath "$2"); shift 2
disk=64 ram=8 cpus=4 pool=default net=yes open=yes tpm=no outbox="" shares=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --disk) disk=$2; shift ;;   --ram) ram=$2; shift ;;   --cpus) cpus=$2; shift ;;
        --pool) pool=$2; shift ;;   --share) shares+=("$2"); shift ;;
        --outbox) outbox=$2; shift ;; --no-net) net=no ;;   --no-open) open=no ;;   --tpm) tpm=yes ;;
        *) die "unknown option $1" ;;
    esac; shift
done

command -v virt-install >/dev/null || die "virt-install is missing (pacman -S virt-install)"
[[ -f "$iso" ]] || die "no such ISO: $iso"
virsh dominfo "$name" >/dev/null 2>&1 && die "a VM called $name already exists"
virsh pool-info "$pool" >/dev/null 2>&1 || die "no libvirt storage pool called $pool (virsh pool-list --all)"

# render node of the GPU the system booted on (the one driving the screens)
render=""
for r in /dev/dri/by-path/*-render; do
    pci=$(basename "$r"); pci=${pci#pci-}; pci=${pci%-render}
    if [[ "$(cat "/sys/bus/pci/devices/$pci/boot_vga" 2>/dev/null)" == 1 ]]; then render=$r; break; fi
    [[ -z "$render" ]] && render=$r
done
[[ -n "$render" ]] || die "no GPU render node in /dev/dri/by-path (3D needs one)"

# shared folders
fs_args=() ro_tags=()
for s in "${shares[@]}"; do
    dir=${s%%:*}; tag=${s#*:}; [[ "$tag" == "$s" ]] && tag=$(basename "$dir")
    [[ -d "$dir" ]] || die "share folder doesn't exist: $dir"
    fs_args+=(--filesystem "source.dir=$(realpath "$dir"),target.dir=$tag,driver.type=virtiofs"); ro_tags+=("$tag")
done
if [[ -n "$outbox" ]]; then
    mkdir -p "$outbox"
    fs_args+=(--filesystem "source.dir=$(realpath "$outbox"),target.dir=outbox,driver.type=virtiofs")
fi
mem_args=(); [[ ${#fs_args[@]} -gt 0 ]] && mem_args=(--memorybacking source.type=memfd,access.mode=shared)
net_args=(--network network=default,model=virtio); [[ $net == no ]] && net_args=(--network none)

info "Creating ${disk} GB disk $name.qcow2 in pool $pool"
virsh vol-create-as "$pool" "$name.qcow2" "${disk}G" --format qcow2 >/dev/null

xml=$(mktemp); trap 'rm -f "$xml"' EXIT
tpm_args=(--tpm none); [[ $tpm == yes ]] && tpm_args=(--tpm emulator,model=tpm-crb,version=2.0)
virt-install --print-xml 1 --name "$name" --memory $((ram * 1024)) --vcpus "$cpus" --cpu host-passthrough \
    --osinfo archlinux \
    --boot firmware=efi,firmware.feature0.name=secure-boot,firmware.feature0.enabled=no,cdrom,hd \
    --disk "vol=$pool/$name.qcow2,bus=virtio" --cdrom "$iso" "${net_args[@]}" \
    --graphics "spice,listen=none,gl.enable=yes,gl.rendernode=$render" \
    --video virtio,accel3d=yes \
    --channel unix,target.type=virtio,target.name=org.qemu.guest_agent.0 \
    --channel spicevmc,target.type=virtio,target.name=com.redhat.spice.0 \
    "${mem_args[@]}" "${fs_args[@]}" "${tpm_args[@]}" > "$xml"

# what virt-install can't express: no USB tablet + server mouse (the "X" cursor fix),
# read-only shares, reboot that reboots
python3 - "$xml" "${ro_tags[@]}" <<'EOF'
import re, sys
p, tags = sys.argv[1], sys.argv[2:]
x = open(p).read()
x = re.sub(r'\s*<input type="tablet"[^>]*/>', '', x)
# virt-install's install-phase XML powers the VM off on reboot; make reboot reboot
x = x.replace('<on_reboot>destroy</on_reboot>', '<on_reboot>restart</on_reboot>')
x = re.sub(r'(<graphics type="spice"[^>]*>)', r'\1\n      <mouse mode="server"/>', x, count=1)
for t in tags:
    x = re.sub(r'(<target dir="%s"/>)' % re.escape(t), r'\1\n      <readonly/>', x)
open(p, 'w').write(x)
EOF

virsh define "$xml" >/dev/null
virsh start "$name" >/dev/null
info "VM $name is booting from $(basename "$iso")"
echo "   In the installer run: install-arch"
echo "   After installing, before it reboots:  $(basename "$0") --eject $name"
[[ ${#ro_tags[@]} -gt 0 || -n "$outbox" ]] && echo "   Shares (mount in the VM): ${ro_tags[*]} ${outbox:+outbox}  ->  sudo mount -t virtiofs TAG /mnt/TAG"
echo "   Mouse: click into the VM to capture it, Ctrl+Alt to release."
[[ $open == yes ]] && command -v virt-manager >/dev/null && (virt-manager --connect "$LIBVIRT_DEFAULT_URI" --show-domain-console "$name" >/dev/null 2>&1 &)
exit 0
