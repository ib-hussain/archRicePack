# Installation commands

This guide covers installing Arch Rice Bootloader on an existing
`archRicePack` virtual machine and running the complete fresh-install entry
points.

## Existing configured Arch virtual machine

Take a VirtualBox snapshot before changing EFI files or firmware variables.

### 1. Confirm that the VM is booted in UEFI mode

```bash
test -d /sys/firmware/efi/efivars && echo "UEFI OK" || echo "BIOS mode — stop here"
```

The command must print `UEFI OK`. Arch Rice Bootloader is an EFI application
and cannot be installed on a legacy-BIOS system. Do not simply enable EFI on an
already installed BIOS VM without first planning a BIOS-to-UEFI conversion.

Secure Boot must be disabled because the current EFI binary is unsigned.

### 2. Confirm that the EFI System Partition is mounted

```bash
findmnt -t vfat -o TARGET,SOURCE,FSTYPE
```

The mount target should normally be `/boot`, `/boot/efi`, or `/efi`.

### 3. Update `archRicePack`

Run these commands as the normal desktop user:

```bash
cd ~/archRicePack
```

```bash
git pull --ff-only origin main
```

Confirm that the installer pins the GNU-EFI-compatible bootloader revision:

```bash
grep '^readonly BOOTLOADER_COMMIT=' installation/install-arch-bootloader.sh
```

The pinned revision should be:

```text
0a76950f089d8e246f508d4128ac3a525b8ce10b
```

### 4. Install the bootloader

```bash
chmod +x installation/install-arch-bootloader.sh
```

```bash
sudo RICE_TARGET_USER="$(id -un)" bash installation/install-arch-bootloader.sh
```

The installer builds the pinned package as the normal user, installs Ploader
on the ESP, keeps GRUB as an independent firmware fallback, and places
`Arch Rice Bootloader` first in the UEFI boot order.

For a non-standard ESP mount, provide its mounted path explicitly:

```bash
sudo RICE_TARGET_USER="$(id -un)" RICE_ESP_MOUNT=/boot/efi bash installation/install-arch-bootloader.sh
```

### 5. Verify the installation

```bash
pacman -Q arch-rice-bootloader
```

```bash
sudo efibootmgr | grep -E 'BootOrder|Arch Rice Bootloader|ArchLinux'
```

```bash
sudo find /boot /boot/efi /efi \( -path '*/EFI/ploader/ploader_x64.efi' -o -path '*/EFI/ArchLinux/grubx64.efi' \) -print 2>/dev/null
```

The result should contain both the Ploader EFI application and the ArchLinux
GRUB fallback. Reboot after both are present:

```bash
sudo reboot
```

The operation is idempotent: rerunning the installer with the same pinned
revision verifies and refreshes the managed EFI files and configuration.

## Fresh Arch installation

> [!WARNING]
> Both disk installers format the selected partitions and destroy data. Check
> `RICE_INSTALL_DISK` carefully and take backups first.

From an Arch installation ISO, install Git and clone the repository:

```bash
pacman -Sy --noconfirm git
```

```bash
git clone https://github.com/ib-hussain/archRicePack.git
```

```bash
cd archRicePack
```

For a UEFI/GPT installation with Arch Rice Bootloader and GRUB fallback:

```bash
RICE_INSTALL_DISK=/dev/nvme0n1 bash installation/uefi-install.sh
```

For a legacy BIOS/MBR installation using GRUB:

```bash
RICE_INSTALL_DISK=/dev/sda bash installation/bios-install.sh
```

The disk path examples are not interchangeable defaults. Use the actual whole
disk reported by `lsblk`, not an individual partition such as
`/dev/nvme0n1p1` or `/dev/sda1`.

## Troubleshooting

- `EFI variables are unavailable` means the VM was not booted with working
  UEFI firmware or `efivarfs` is unavailable.
- `Secure Boot is enabled` means Secure Boot must be disabled before using the
  unsigned build.
- GNU-EFI errors involving `ReallocatePool` or `AsciiStrLen` indicate an old
  repository checkout. Run `git pull --ff-only origin main` and retry.
- If `git pull --ff-only` reports local divergence, do not reset or delete the
  local changes. Review or commit them before updating.
