# Owner-managed Secure Boot on Arch Linux LTS

Use this on the installed x86-64 Arch machine with a FAT ESP at `/boot`,
mkinitcpio, the standard `linux-lts` kernel and the Arch Rice picker.
It requires firmware that can **append** an X.509 certificate to the UEFI
allowed signature database (`db`). A GitHub identity alone does not confer
firmware trust. No command here resets PK, KEK, db or dbx.

## One command per machine

Take a VM snapshot including NVRAM. Have recovery media and any disk
recovery keys available. Boot your normal installed LTS entry with your
usual root, encryption and graphics options. Check `cat /proc/cmdline` for
one-off debugging flags or secrets before proceeding. The installer saves
those options without BOOT_IMAGE and initrd in a root-owned file.
The UKI includes the command line and is readable on the ESP.

Start with Secure Boot off. Run this same command again after each requested
firmware change or reboot. If you already ran `--sign-local` or `prepare`,
it reuses your signing key and checks the prepared files.

```bash
cd ~/archRicePack && git pull --ff-only origin main && sudo bash installation/secure/secure-boot.sh setup
```

1. The first run prepares and signs the boot chain. Back up the owner key as described below.
2. In VirtualBox Setup Mode it installs efitools if needed and appends the public certificate once. Follow the printed host instruction for the missing Platform Key. On physical machines, use the firmware menu below to append the certificate if missing.
3. Rerun the command. Once it confirms User Mode and the certificate, it activates the signed picker path and update hook.
4. Reboot with Secure Boot still off. Choose Arch at the picker, rerun the command and check for the stub indication.
5. After a successful test, enable Secure Boot in firmware, boot Arch and rerun the command. Wait for **Firmware Secure Boot active**. Earlier prompts mean setup is pending.

The following sections explain these stages. The individual subcommands
are optional for troubleshooting. Skip them when using `setup`.

## 1. Preparation

Preparation also runs the standard local-signing install. It keeps the
normal GRUB target selected, builds signed files under `/boot/EFI/ArchRice`,
and prints the SHA-256 fingerprint. It needs sufficient space on `/boot`
for a UKI and staged updates. If a check fails, stop before changing firmware.

Back up `/etc/arch-rice-bootloader/signing/` securely offline. Never publish
`db.key`, put it on the ESP or include it in a VM or ISO you distribute.
Local automated signing assumes trusted root access. Only the public
certificate is exported. Check its fingerprint against the local copy.

```bash
sudo sha256sum /etc/arch-rice-bootloader/signing/db.cer /boot/EFI/ArchRice/owner.cer
```

## 2. Enroll the public certificate in firmware

### VirtualBox reports “platform key (PK) is not enrolled”

Leave UEFI on and Secure Boot off. Back up the powered-off VM including
its .nvram file. Do not reset the keys or initialize a new variable store.
If setup printed **VirtualBox db ready**, skip to Windows PowerShell. The picker certificate
belongs in db. VirtualBox uses its own separate Platform Key.

In the Arch guest, while still in Setup Mode, run

```bash
cd ~/archRicePack && git pull --ff-only origin main && sudo pacman -S --needed efitools && sudo bash installation/secure/secure-boot.sh vbox-db
```

This checks the prepared chain and appends the local public certificate
only if missing. Wait for **VirtualBox db ready**. If it fails, stop here.
Fully power off the guest, close the settings window and run the following
in Windows PowerShell. Substitute the exact VM name if different.

```powershell
& "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe" modifynvram "Archlinux" enrollorclpk
& "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe" modifynvram "Archlinux" secureboot --disable
```

Check that both commands succeed. The second command keeps enforcement
off for the test boot. Boot Arch and continue directly to step 3. The
activation check verifies both User Mode and the owner certificate.
If the host reports an unknown command, check its version and the
[Oracle command reference](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/vboxmanage.html).
This procedure adds no Microsoft keys. Additional operating systems may
require their own existing trust entries.

### Firmware with a key management menu

Both hashes must match. In the machine's UEFI setup, open Secure Boot key
management. If supported, select the allowed signature database **db**,
choose append or enroll from file, and select `EFI/ArchRice/owner.cer` on
the FAT partition. Verify the fingerprint. Save with enforcement still off
and boot Arch again. Menu names depend on the firmware. This uses direct
firmware trust. MOK enrollment alone cannot authenticate the first picker.

If the firmware only offers replacement, key deletion or a factory reset,
stop here. A machine in Setup Mode without a platform key needs its platform
owner to provision a trusted PK and KEK before activation. Do not erase
factory or Microsoft certificates. The activation check requires the exact
owner certificate in db and User Mode.

## 3. Activate and test

```bash
cd ~/archRicePack && sudo bash installation/secure/secure-boot.sh activate
```

Reboot once with enforcement off. Choose Arch at the picker. Verify that
Arch starts normally and `bootctl status` identifies systemd-stub. Only
then enable Secure Boot in UEFI settings, start Arch and run

```bash
cd ~/archRicePack && sudo bash installation/secure/secure-boot.sh verify
```

Verification checks the firmware state, enrolled certificate, installed
EFI signatures, selected configuration, hook and presence of the stub
indicator. It checks local consistency. It cannot provide remote attestation.

## Boot and recovery

The owner signs Ploader, shim, a restricted GRUB and a Unified Kernel Image
(UKI). The UKI binds the systemd stub, kernel, initramfs and command line
under one signature. The restricted GRUB has an embedded instruction to
chainload that UKI and halt on failure. It does not load the editable
`grub.cfg`, its tune or its interactive menu. Firmware and shim may
briefly redraw the screen. The regular picker keeps its 720p preference.
Other OS loaders must independently satisfy firmware policy.

The normal ArchLinux GRUB entry remains on disk for recovery with Secure
Boot off. With enforcement on, firmware can launch the signed
`EFI/ArchRice/linux.efi` directly. After a refresh, a verified previous
image may also be available at `EFI/ArchRice/previous.efi`. It can require
matching kernel modules. These signatures do not protect the root filesystem
or prevent rollback to an older trusted image.

If boot fails, switch Secure Boot off, select the original ArchLinux entry
in firmware and run

```bash
cd ~/archRicePack && sudo bash installation/secure/secure-boot.sh restore
```

This restores the standard picker and removes the update hook. It keeps
the owner key, firmware enrollment and recovery files.

## Updates

A pacman post-transaction hook refreshes signed images on kernel, microcode,
initramfs tooling, Plymouth, systemd and bootloader package changes.
After manual changes to mkinitcpio or the saved command line at
`/etc/arch-rice-bootloader/secure/cmdline`, run

```bash
sudo /usr/local/lib/arch-rice-secure/secure-boot.sh refresh
```

Check for errors before rebooting. The installed refresh helper uses
root-owned files and never fetches or executes the user's Git checkout.
The standard installer delegates to refresh while secure mode is active.
For a new signing workflow release, restore with enforcement off, update
the checkout and prepare again. Existing owner keys are reused.

The helper checks SHA-256 digests for Debian shim-unsigned 16.1 and Arch
GRUB 2.16-1. It also checks the Arch package signature with pacman-key.
GRUB runs from a separate extracted toolset so the older desktop snapshot
can keep its standard recovery GRUB. These two pinned dependencies require
review when security updates or revocations are published. Neither shim
verification nor SBAT checks are disabled.

## Test scope

An isolated QEMU/OVMF test with temporary keys booted Arch LTS 6.18.71
through Ploader, shim 16.1 and restricted Arch GRUB 2.16 to a diagnostic
initramfs reporting SecureBoot=1. Firmware rejected an untrusted picker
and the verified chain rejected an unsigned UKI. The older Arch GRUB
2.12.r359 build failed shim verification. This test used a diagnostic
initramfs and disposable firmware variables. The installed desktop, disk
unlock and actual VM enrollment require the local checks above.
