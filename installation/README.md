# Disk installation files

- `uefi-install.sh` is the destructive GPT/UEFI entry point.
- `bios-install.sh` is the destructive DOS/MBR legacy-BIOS entry point.
- `uefi-chroot.sh` and `bios-chroot.sh` select a boot mode and delegate to
  `chroot-common.sh`.
- `chroot-common.sh` configures locale, account, snapshot packages, GRUB, GDM,
  and the one-time GNOME 48 X11 post-login stage.

The two installers intentionally share one desktop pipeline. Do not add package
or GNOME setup to only one boot mode.

`grubFile.txt` and `linux-grubMaker-template.txt` are historical references;
the active GRUB policy is generated idempotently by `chroot-common.sh` and the
asset stage.

See the repository `README.md` before running either installer. Both format
partitions and therefore destroy data on the selected target.
