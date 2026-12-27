# Disk installation files

See [`installation.md`](installation.md) for the exact existing-VM,
verification, reboot, and fresh-install commands.

- `uefi-install.sh` is the destructive GPT/UEFI entry point.
- `bios-install.sh` is the destructive DOS/MBR legacy-BIOS entry point.
- `uefi-chroot.sh` and `bios-chroot.sh` select a boot mode and delegate to
  `chroot-common.sh`.
- `chroot-common.sh` configures locale, account, snapshot packages, the
  bootloader, GDM, and the one-time GNOME 48 X11 post-login stage.
- `install-arch-bootloader.sh` builds the exact pinned `arch-bootloader`
  revision as the normal target user and installs it on the mounted ESP.

The two installers intentionally share one desktop pipeline. Do not add package
or GNOME setup to only one boot mode.

On x86-64 UEFI installations, Arch Rice Bootloader is the visible firmware
picker. Its managed Arch entry chainloads GRUB, which remains installed as an
independent firmware fallback. Windows and removable-media discovery remain
enabled. Legacy BIOS installations continue to use GRUB directly because an
EFI application cannot boot in BIOS mode.

The UEFI build is unsigned. The installer stops when Secure Boot is enabled;
do not disable that check without first implementing and testing a signing or
shim workflow. `RICE_ESP_MOUNT` can identify a non-standard mounted FAT ESP;
otherwise `/boot`, `/boot/efi`, and `/efi` are checked in that order.

`grubFile.txt` and `linux-grubMaker-template.txt` were historical references in this folder and now present in the `archive-settings/` folder.
The active GRUB and Ploader policies are generated idempotently by
`chroot-common.sh` and the boot-asset stage.

See the repository `README.md` before running either installer. Both format
partitions and therefore destroy data on the selected target.
