# Installation commands

This guide covers installing Arch Rice Bootloader on an existing
`archRicePack` virtual machine and running the complete fresh-install entry
points.

## Existing configured Arch virtual machine

Take a VirtualBox snapshot before changing EFI files or firmware variables.

### Updating an existing UEFI installation

To upgrade the picker and install the Arch startup splash, run the following
as your normal user. Leave room in `/boot` for larger initramfs images and
in `/var/tmp` for temporary backups. The installer rebuilds each standard
`linux*.preset`, including `linux-lts` and its configured fallback.

```bash
cd ~/archRicePack && git pull --ff-only origin main && sudo RICE_TARGET_USER="$(id -un)" bash installation/install-arch-bootloader.sh
```

This refreshes the managed `ploader.conf`, including the ten-second timeout,
and replaces any local diagnostic settings. Check the installed revision
and EFI files in step 5 before rebooting. No manual GRUB reinstall is needed.

### Signing and Secure Boot

**For the full Secure Boot chain, follow [Secure Boot on Arch LTS](secure-boot.md).**
Start with enforcement off and a recovery backup. Run the same command
after each requested firmware step or reboot. It includes local signing.

```bash
cd ~/archRicePack && git pull --ff-only origin main && sudo bash installation/secure/secure-boot.sh setup
```

### Picker-only signing

The standard installation below signs only the picker. An active secure
installation redirects the standard installer to the signed image refresh
so that desktop setup cannot overwrite the verified boot path.

Version `1-2` installs the signed [Ploader v1 release](https://github.com/ib-hussain/arch-bootloader/tree/v1/release/1).
The installer checks the pinned binary hash and EFI signature before copying,
then verifies the installed image. The one-time release key was discarded.
The certificate identifies Ibrahim Hussain (ib-hussain) by a self-asserted
name. The signature applies to the EFI application only.

For a persistent personal key, use this command instead of the normal upgrade.
It builds from the pinned source and signs Ploader on this machine.

```bash
cd ~/archRicePack && git pull --ff-only origin main && sudo RICE_TARGET_USER="$(id -un)" bash installation/install-arch-bootloader.sh --sign-local
```

Future managed installs automatically reuse the local key. Back up
`/etc/arch-rice-bootloader/signing/` securely offline. Never share the
unencrypted root-only `db.key` or include it in a distributable VM or ISO.
Only `db.cer` and `db.pem` are public. Check the local installation with

```bash
sudo sbverify --cert /etc/arch-rice-bootloader/signing/db.pem /boot/EFI/ploader/ploader_x64.efi
sudo openssl x509 -in /etc/arch-rice-bootloader/signing/db.pem -noout -subject -fingerprint -sha256
```

**Keep Secure Boot disabled for this installer.** It does not enroll firmware
keys, change the trust database, sign GRUB or authenticate the kernel and
initramfs. A valid signature alone cannot establish that chain. Do not clear
existing firmware keys. The independent GRUB recovery entry also needs trust
before you can rely on it under Secure Boot.

### What changes after selecting Arch

![1280×720 Arch Rice splash captured in a UEFI VM](https://raw.githubusercontent.com/ib-hussain/arch-bootloader/b04b8b2fb472212469d5cca5388daa5f89f1c8ba/docs/arch-splash.png)

Both Enter and automatic selection draw the white Arch mark and the start
of the bar on black. Hidden GRUB displays a matching still and keeps the
graphics mode. Plymouth then advances the bar using its startup estimate.
The first part can stay still while GRUB reads the kernel and initramfs.
There is no added wait. A graphics driver mode change can briefly blank the
display. Other OS entries keep their own boot screens.

The installer sets the `arch-rice` Plymouth theme, adds a mkinitcpio drop-in
at `/etc/mkinitcpio.conf.d/90-arch-rice.conf` and checks the rebuilt primary
images for the script, graphics and prompt fonts. The hook runs after
`systemd` or `udev` and before standard disk unlocking. Custom presets
using an explicit configuration may skip drop-ins. If the rebuild or image
check fails, the installer attempts to restore the original images and
splash files. Resolve the error before rebooting.

### 1. Confirm that the VM is booted in UEFI mode

```bash
test -d /sys/firmware/efi/efivars && echo "UEFI OK" || echo "BIOS mode — stop here"
```

The command must print `UEFI OK`. Arch Rice Bootloader is an EFI application
and cannot be installed on a legacy-BIOS system. Do not simply enable EFI on an
already installed BIOS VM without first planning a BIOS-to-UEFI conversion.

Secure Boot must remain disabled until the full chain is trusted.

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
b04b8b2fb472212469d5cca5388daa5f89f1c8ba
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
Ploader defaults to 1280×720 and only requests modes within those
dimensions. It prefers smaller widescreen modes over other shapes.
If all candidates fail, it leaves the firmware mode unchanged.
GRUB starts with 1280×720 and retains the separate fallback order in
`installation/splash/grub.cfg` if that mode is unavailable. The wallpaper fills the screen with a centred crop, and
the controls scale with screen height. No VirtualBox host settings or
separate `arch-bootloader` checkout are required.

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
sudo sh -c 'cert=/usr/share/arch-rice-bootloader/ib-hussain.pem; if test -d /etc/arch-rice-bootloader/signing; then cert=/etc/arch-rice-bootloader/signing/db.pem; fi; sbverify --cert "$cert" /boot/EFI/ploader/ploader_x64.efi'
```

This checks the signature on the EFI application that
was copied to the ESP. Adjust the ESP path when it is not mounted at `/boot`.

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

For the standard LTS install, check the splash files and kernel arguments.

```bash
plymouth-set-default-theme
sudo lsinitcpio /boot/initramfs-linux-lts.img | grep -F 'arch-rice/arch-rice.script'
sudo grep -E 'background_image .*arch-rice[.]png|set gfxpayload=keep|^[[:space:]]*linux[[:space:]].*splash' /boot/grub/grub.cfg
```

Expect `arch-rice`, the embedded theme script, the matching background,
`gfxpayload=keep` and `quiet splash` on the normal Linux entry. A manual
`grub-mkconfig` can restore the two routine loading messages. Rerun the
upgrade command above to regenerate the quiet entries. The installer leaves
the distribution's GRUB generator scripts untouched.

Check the display settings on the mounted ESP.

```bash
sudo grep -E '^(resolution|banner_scale|timeout) ' /boot/EFI/ploader/ploader.conf
```

Expect `resolution widescreen`, `banner_scale fillscreen` and `timeout 10`.
To keep the firmware's initial resolution, remove the `resolution` line
from the installed file. Rerunning the installer restores the managed settings.

For the first test boot, optionally enable Ploader diagnostic logging and a
longer picker timeout (assuming the ESP is mounted at `/boot`):

```bash
sudo sed -i -E 's/^timeout[[:space:]]+.*/timeout 20/; /^[[:space:]]*log_level[[:space:]]/d' /boot/EFI/ploader/ploader.conf && printf '\nlog_level 2\n' | sudo tee -a /boot/EFI/ploader/ploader.conf
```

Reboot only after installation reports success and both EFI files are present:

```bash
sudo reboot
```

The [1280×720 picker](https://github.com/ib-hussain/arch-bootloader/blob/b04b8b2fb472212469d5cca5388daa5f89f1c8ba/docs/uefi-picker.png)
shows the blue Arch wallpaper, Arch icon, selection arrow, utility icons
and a countdown. On a [1024×768 display](https://github.com/ib-hussain/arch-bootloader/blob/b04b8b2fb472212469d5cca5388daa5f89f1c8ba/docs/uefi-picker-4x3.png),
the left and right edges of the wallpaper are cropped. Press Enter to boot immediately or wait ten seconds for
automatic boot. GRUB then loads Linux without a second OS selection.
The Arch logo should stay on black through normal startup.
Press Esc during GRUB's hidden one-second timeout for recovery.
The independent ArchLinux firmware entry also remains available.
To debug a boot, press Esc while Plymouth is running for details. To disable
the splash once, open GRUB with Esc, press `e`, remove `quiet splash` from
the Linux line, append `plymouth.enable=0`, and press Ctrl+X. Disk unlock
and other interactive requests still appear when the system needs input.

If you enabled logging before reboot, read Ploader's UTF-16LE log.
Check its timestamp and timeout. With logging disabled, an older log may
still be present. Look for `Active display resolution` to see the actual mode,
`Decoded banner: 1800x1012` for the source image and, if you let the
countdown finish, `Menu timeout expired` followed by the GRUB launch.

```bash
sudo bash -c 'for f in /boot/EFI/ploader/ploader.log /boot/ploader.log; do if [[ -f "$f" ]]; then echo "=== $f ==="; iconv -f UTF-16LE -t UTF-8 "$f"; fi; done'
```

Once the graphical boot is verified, restore the normal ten-second timeout
and disable logging:

```bash
sudo sed -i -E 's/^timeout[[:space:]]+.*/timeout 10/; /^[[:space:]]*log_level[[:space:]]/d' /boot/EFI/ploader/ploader.conf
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
- `Secure Boot is enabled` stops installation to protect the existing boot
  chain. See [signing and Secure Boot](#signing-and-secure-boot).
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
