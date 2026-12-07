#!/usr/bin/env bash
# Destructive legacy BIOS/MBR installer. Run from the Arch installation ISO
# after reviewing the disk and partition settings below.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"

DISK="${RICE_INSTALL_DISK:-/dev/sda}"
KERNEL_CHOICE="${RICE_KERNEL:-linux-lts}"
SWAP_SIZE="${RICE_SWAP_SIZE:-8G}"
PACMAN_CONFIG="$REPO_ROOT/configs/pacman/pacman-bootstrap.conf"
TARGET_PACMAN_CONFIG="$REPO_ROOT/configs/pacman/pacman.conf"

partition_path() {
    local disk="$1"
    local number="$2"
    case "$disk" in
        *[0-9]) printf '%sp%s\n' "$disk" "$number" ;;
        *) printf '%s%s\n' "$disk" "$number" ;;
    esac
}

SWAP_PART="$(partition_path "$DISK" 1)"
ROOT_PART="$(partition_path "$DISK" 2)"

fail() {
    printf 'bios-install: %s\n' "$*" >&2
    exit 1
}

cleanup_mounts() {
    swapoff "$SWAP_PART" >/dev/null 2>&1 || true
    umount -R /mnt >/dev/null 2>&1 || true
}

[[ "$EUID" -eq 0 ]] || fail "run this script as root from the Arch ISO"
[[ -b "$DISK" ]] || fail "install disk is not a block device: $DISK"
[[ ! -d /sys/firmware/efi ]] ||
    fail "the ISO is booted in UEFI mode; use installation/uefi-install.sh"
[[ -f "$PACMAN_CONFIG" && -f "$TARGET_PACMAN_CONFIG" ]] ||
    fail "the repository GNOME 48/X11 pacman configuration is missing"

case "$KERNEL_CHOICE" in
    linux|linux-lts|linux-zen|linux-hardened) ;;
    *) fail "unsupported kernel package: $KERNEL_CHOICE" ;;
esac

printf '%s\n' \
    "Legacy BIOS installation target: $DISK" \
    "Expected swap partition:        $SWAP_PART ($SWAP_SIZE recommended)" \
    "Expected root partition:        $ROOT_PART (remaining space)" \
    "" \
    "ALL EXISTING DATA ON FORMATTED PARTITIONS WILL BE LOST."
read -r -p "Type the exact disk path ($DISK) to continue: " confirmation
[[ "$confirmation" == "$DISK" ]] || fail "confirmation did not match; no changes made"

ping -c 2 archlinux.org >/dev/null || fail "network connectivity check failed"

printf '%s\n' \
    "Create a DOS/MBR partition table in cfdisk:" \
    "  1. $SWAP_PART — Linux swap, about $SWAP_SIZE" \
    "  2. $ROOT_PART — Linux filesystem, remaining space, bootable"
cfdisk "$DISK"
command -v partprobe >/dev/null 2>&1 && partprobe "$DISK"
udevadm settle

[[ -b "$SWAP_PART" ]] || fail "swap partition was not created: $SWAP_PART"
[[ -b "$ROOT_PART" ]] || fail "root partition was not created: $ROOT_PART"

swapoff "$SWAP_PART" >/dev/null 2>&1 || true
umount -R /mnt >/dev/null 2>&1 || true
trap cleanup_mounts EXIT
mkswap -f "$SWAP_PART"
swapon "$SWAP_PART"
mkfs.ext4 -F "$ROOT_PART"
mount "$ROOT_PART" /mnt

# Use one historical repository snapshot for the base and desktop. Mixing a
# current base with GNOME 48 packages would be an unsupported partial upgrade.
pacstrap -C "$PACMAN_CONFIG" /mnt base "$KERNEL_CHOICE" linux-firmware
genfstab -U /mnt > /mnt/etc/fstab
install -Dm644 "$TARGET_PACMAN_CONFIG" /mnt/etc/pacman.conf

# Run the matching chroot stage from this exact checkout. That stage creates
# the user, bootloader, GNOME 48/X11 desktop, and first-login configuration.
rm -rf -- /mnt/root/archRicePack
cp -a -- "$REPO_ROOT" /mnt/root/archRicePack
arch-chroot /mnt /usr/bin/env \
    RICE_INSTALL_DISK="$DISK" \
    RICE_TARGET_USER="${RICE_TARGET_USER:-ibrahim}" \
    RICE_HOSTNAME="${RICE_HOSTNAME:-ibLaptop}" \
    /bin/bash /root/archRicePack/installation/bios-chroot.sh

swapoff "$SWAP_PART"
umount -R /mnt
trap - EXIT

printf '%s\n' \
    "Legacy BIOS installation complete." \
    "Remove the installation media and reboot."
