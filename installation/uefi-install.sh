#!/usr/bin/env bash
# Destructive UEFI/GPT installer. Run from an Arch installation ISO booted in
# UEFI mode after reviewing the disk and partition settings below.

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

EFI_PART="$(partition_path "$DISK" 1)"
SWAP_PART="$(partition_path "$DISK" 2)"
ROOT_PART="$(partition_path "$DISK" 3)"

fail() {
    printf 'uefi-install: %s\n' "$*" >&2
    exit 1
}

cleanup_mounts() {
    swapoff "$SWAP_PART" >/dev/null 2>&1 || true
    umount -R /mnt >/dev/null 2>&1 || true
}

[[ "$EUID" -eq 0 ]] || fail "run this script as root from the Arch ISO"
[[ -b "$DISK" ]] || fail "install disk is not a block device: $DISK"
[[ -d /sys/firmware/efi/efivars ]] ||
    fail "the ISO is not booted in UEFI mode; use installation/bios-install.sh for legacy BIOS"
[[ -f "$PACMAN_CONFIG" && -f "$TARGET_PACMAN_CONFIG" ]] ||
    fail "the repository GNOME 48/X11 pacman configuration is missing"

case "$KERNEL_CHOICE" in
    linux|linux-lts|linux-zen|linux-hardened) ;;
    *) fail "unsupported kernel package: $KERNEL_CHOICE" ;;
esac

printf '%s\n' \
    "UEFI installation target: $DISK" \
    "Expected EFI partition:  $EFI_PART (512 MiB–1 GiB)" \
    "Expected swap partition: $SWAP_PART ($SWAP_SIZE recommended)" \
    "Expected root partition: $ROOT_PART (remaining space)" \
    "" \
    "ALL EXISTING DATA ON FORMATTED PARTITIONS WILL BE LOST."
read -r -p "Type the exact disk path ($DISK) to continue: " confirmation
[[ "$confirmation" == "$DISK" ]] || fail "confirmation did not match; no changes made"

ping -c 2 archlinux.org >/dev/null || fail "network connectivity check failed"

printf '%s\n' \
    "Create a GPT partition table in cfdisk:" \
    "  1. $EFI_PART — EFI System, 512 MiB–1 GiB" \
    "  2. $SWAP_PART — Linux swap, about $SWAP_SIZE" \
    "  3. $ROOT_PART — Linux filesystem, remaining space"
cfdisk "$DISK"
command -v partprobe >/dev/null 2>&1 && partprobe "$DISK"
udevadm settle

[[ -b "$EFI_PART" ]] || fail "EFI partition was not created: $EFI_PART"
[[ -b "$SWAP_PART" ]] || fail "swap partition was not created: $SWAP_PART"
[[ -b "$ROOT_PART" ]] || fail "root partition was not created: $ROOT_PART"

swapoff "$SWAP_PART" >/dev/null 2>&1 || true
umount -R /mnt >/dev/null 2>&1 || true
trap cleanup_mounts EXIT
mkfs.fat -F32 "$EFI_PART"
mkswap -f "$SWAP_PART"
swapon "$SWAP_PART"
mkfs.ext4 -F "$ROOT_PART"
mount "$ROOT_PART" /mnt
mount --mkdir "$EFI_PART" /mnt/boot

# The base and GNOME desktop must come from one coherent archive snapshot.
pacstrap -C "$PACMAN_CONFIG" /mnt base "$KERNEL_CHOICE" linux-firmware
genfstab -U /mnt > /mnt/etc/fstab
install -Dm644 "$TARGET_PACMAN_CONFIG" /mnt/etc/pacman.conf

rm -rf -- /mnt/root/archRicePack
cp -a -- "$REPO_ROOT" /mnt/root/archRicePack
arch-chroot /mnt /usr/bin/env \
    RICE_INSTALL_DISK="$DISK" \
    RICE_TARGET_USER="${RICE_TARGET_USER:-ibrahim}" \
    RICE_HOSTNAME="${RICE_HOSTNAME:-ibLaptop}" \
    /bin/bash /root/archRicePack/installation/uefi-chroot.sh

swapoff "$SWAP_PART"
umount -R /mnt
trap - EXIT

printf '%s\n' \
    "UEFI installation complete." \
    "Arch Rice Bootloader is primary; GRUB remains available as a firmware fallback." \
    "Remove the installation media and reboot."
