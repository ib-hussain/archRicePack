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
cd ~/archRicePack && git pull --ff-only origin main
```

Confirm that the installer pins the updated wallpaper-rendering and
GNU-EFI-compatible bootloader revision:

```bash
grep '^readonly BOOTLOADER_COMMIT=' installation/install-arch-bootloader.sh
```

The pinned revision should be:

```text
6114b5a18dec7c033fb05a9b4ecde6eaab910d59
```

### 4. Install the bootloader

```bash
sudo RICE_TARGET_USER="$(id -un)" bash installation/install-arch-bootloader.sh
```

The installer builds the pinned package as the normal user, installs Ploader
on the ESP, keeps GRUB as an independent firmware fallback, and places
`Arch Rice Bootloader` first in the UEFI boot order. It backs up the existing
GRUB configuration and validates a new configuration with a hidden
one-second timeout. Ploader is the only visible OS picker; its Arch Linux
entry chainloads GRUB to load the installed Linux kernel and initramfs.
The installer writes the backend policy to both `/etc/default/grub` and
`/etc/default/grub.d/zz-arch-rice-bootloader.cfg`. This prevents the older
`99-arch-rice-pack.cfg` drop-in from reverting GRUB to a visible menu.
If the hidden configuration cannot be generated, a valid previous GRUB
configuration is preserved and Ploader installation continues with an
explicit warning. A second GRUB menu may remain until the conflict is resolved.
The ESP normally retains the firmware's active graphics mode rather than
forcing the largest offered resolution. There is no requirement to clone
`arch-bootloader` manually.

For a non-standard ESP mount, provide its mounted path explicitly:

```bash
sudo RICE_TARGET_USER="$(id -un)" RICE_ESP_MOUNT=/boot/efi bash installation/install-arch-bootloader.sh
```

### 5. Verify the installation

```bash
pacman -Q arch-rice-bootloader
```

```bash
cat /usr/share/arch-rice-bootloader/SOURCE_COMMIT
```

Verify that the printed revision matches the pin in step 3.

```bash
sudo cmp -s /usr/share/arch-rice-bootloader/ploader_x64.efi /boot/EFI/ploader/ploader_x64.efi && echo "EFI binary matches installed package"
```

The package revision alone is not enough: this confirms the new EFI binary
was actually copied to the ESP. Adjust the ESP path when it is not mounted at `/boot`.

```bash
sudo efibootmgr | grep -E 'BootOrder|Arch Rice Bootloader|ArchLinux'
```

```bash
sudo find /boot /boot/efi /efi \( -path '*/EFI/ploader/ploader_x64.efi' -o -path '*/EFI/ArchLinux/grubx64.efi' \) -print 2>/dev/null
```

The result should contain both the Ploader EFI application and the ArchLinux
GRUB fallback. Verify the generated GRUB configuration:

```bash
sudo grep -E 'set timeout_style=hidden|set timeout=1' /boot/grub/grub.cfg
```

For the first test boot, optionally enable Ploader diagnostic logging and a
longer picker timeout (assuming the ESP is mounted at `/boot`):

```bash
sudo sed -i -E 's/^timeout[[:space:]]+.*/timeout 20/; /^[[:space:]]*log_level[[:space:]]/d' /boot/EFI/ploader/ploader.conf && printf '\nlog_level 2\n' | sudo tee -a /boot/EFI/ploader/ploader.conf
```

Reboot only after installation reports success and both EFI files are present:

```bash
sudo reboot
```

The expected result is a visible Arch Rice Bootloader picker with its
wallpaper and icons, followed by Arch Linux booting through GRUB without a
second OS selection. GRUB can still be selected separately from the firmware
boot menu; press Esc during its hidden timeout to access its recovery menu.

After the test, retrieve Ploader's UTF-16LE log rather than the Linux journal:

```bash
sudo bash -c 'for f in /boot/EFI/ploader/ploader.log /boot/ploader.log; do if [[ -f "$f" ]]; then echo "=== $f ==="; iconv -f UTF-16LE -t UTF-8 "$f"; fi; done'
```

Once the graphical boot is verified, restore the normal five-second timeout
and disable logging:

```bash
sudo sed -i -E 's/^timeout[[:space:]]+.*/timeout 5/; /^[[:space:]]*log_level[[:space:]]/d' /boot/EFI/ploader/ploader.conf
```

For an ESP mounted elsewhere, substitute its actual mount point in the
configuration and diagnostic commands.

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
- If the picker is not visible or the wallpaper is corrupted, leave GRUB
  installed and enable Ploader logging as described above. A firmware boot
  entry alone does not establish that its graphical renderer is working.
- If GRUB's configuration regeneration or validation fails, the installer
  restores the previous defaults, drop-in and generated menu. With a valid
  previous GRUB configuration, it will warn and finish installing Ploader;
  otherwise it stops with an error and you should not reboot. The initial
  backup files have the suffix `.pre-arch-rice-backend`.
- If `git pull --ff-only` reports local divergence, do not reset or delete the
  local changes. Review or commit them before updating.
