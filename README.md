# archRicePack

`archRicePack` builds Ibrahim's preferred macOS-inspired GNOME desktop on Arch
Linux. It mirrors the personal files, GNOME settings, package coverage, and
daily extensions maintained in `ubuntuRicePack`, while deliberately using a
native **GNOME 48 X11 session** instead of Wayland.

## Compatibility policy

This is not a normal rolling-release Arch setup. GNOME 49 removed the normal
dedicated GNOME X11 session, so this repository uses one coherent Arch Linux
Archive snapshot from **2025-09-21**:

| Component | Required state |
| --- | --- |
| Arch repositories | `2025/09/21` archive snapshot |
| GNOME Shell | 48.5 |
| Mutter | 48.5 |
| GDM | 48.0 |
| GNOME session | Native Xorg session |
| Wayland in GDM | Disabled |

The repository installs:

- a complete snapshot-only `/etc/pacman.conf`;
- `IgnoreGroup` and `IgnorePkg` GNOME guards;
- a pre-transaction hook that rejects mixed repositories and non-GNOME-48
  package states; and
- extension metadata restricted to GNOME Shell 48.

> [!WARNING]
> Freezing the entire system avoids Arch's unsupported partial-upgrade state,
> but it also freezes official security and bug-fix updates at 2025-09-21.
> Do not replace only GNOME packages, add live Arch mirrors, or run a partial
> upgrade. Moving to a newer base must be designed and tested as a complete
> snapshot migration.

## Existing Arch installation

Clone the repository as the desktop user:

```bash
git clone https://github.com/ib-hussain/archRicePack.git
cd archRicePack
chmod +x install-rice.sh installation/*.sh scripts/*.sh
```

If the machine is not already on the repository snapshot and GNOME 48, switch
to a text TTY (`Ctrl`+`Alt`+`F3`), stop the graphical session, and run the
one-time full reconciliation:

```bash
sudo systemctl isolate multi-user.target
cd ~/archRicePack
./install-rice.sh --prepare-x11
sudo reboot
```

At GDM, choose **GNOME on Xorg**. Verify the session and apply the desktop:

```bash
echo "$XDG_SESSION_TYPE"   # must print: x11
cd ~/archRicePack
./install-rice.sh --user-session
```

The user-session installer refuses to run from a TTY, Wayland, root, or an
unsupported GNOME version. If a system mode is launched with `sudo` outside a
chroot, it returns to the selected normal user instead of producing root-owned
home files.

## Fresh Arch installation

Both disk installers are destructive. Boot the official Arch ISO, connect to
the network, install Git in the live environment if needed, and clone the
repository:

```bash
pacman -Sy --noconfirm git
git clone https://github.com/ib-hussain/archRicePack.git
cd archRicePack
```

UEFI example:

```bash
RICE_INSTALL_DISK=/dev/nvme0n1 bash installation/uefi-install.sh
```

Legacy BIOS example:

```bash
RICE_INSTALL_DISK=/dev/sda bash installation/bios-install.sh
```

The scripts require an exact disk-path confirmation, open `cfdisk`, validate
the expected partitions, format and mount them, install the snapshot base,
enter the shared chroot pipeline, install the bootloader, and unmount the
target. UEFI installs use Arch Rice Bootloader with GRUB retained underneath;
legacy BIOS installs use GRUB directly. Defaults can be changed with
environment variables:

| Variable | Default | Purpose |
| --- | --- | --- |
| `RICE_INSTALL_DISK` | `/dev/sda` | Whole installation disk |
| `RICE_KERNEL` | `linux-lts` | Arch kernel package |
| `RICE_SWAP_SIZE` | `8G` | Partitioning guidance |
| `RICE_TARGET_USER` | `ibrahim` | Desktop account |
| `RICE_HOSTNAME` | `ibLaptop` | Installed hostname |
| `RICE_ESP_MOUNT` | auto-detected | Mounted FAT ESP for a non-standard existing installation |

Passwords are set interactively in chroot. After the first boot, log into
**GNOME on Xorg**; the one-shot post-login stage applies dconf and extensions.

## Bootloader policy

On x86-64 UEFI systems, the macOS-style **Arch Rice Bootloader** is the visible
ten-second boot picker. The repository builds and installs the exact pinned
[`arch-bootloader`](https://github.com/ib-hussain/arch-bootloader) revision
`b04b8b2fb472212469d5cca5388daa5f89f1c8ba`; it does not follow that
repository's moving `main` branch during installation.

After **Arch Linux** is selected, Ploader displays a white Arch mark
and a thin progress bar on black. GRUB uses a matching still frame, then
Plymouth in the initramfs advances the bar. This requires standard Arch
mkinitcpio Linux presets. See the [upgrade and recovery instructions](installation/installation.md).

The managed **Arch Linux** entry chainloads
`\EFI\ArchLinux\grubx64.efi`. GRUB stays installed with a hidden one-second
menu and its own firmware entry, so it remains a recovery path even if Ploader
is damaged. Windows, external-drive, and optical-media discovery stay enabled.
The UEFI installer disables os-prober only in GRUB's backend so that it does
not force a second OS picker, and validates a staged GRUB configuration before
replacing the working one. The policy is set in the base defaults file and a
late managed `zz-arch-rice-bootloader.cfg` drop-in, so older rice-pack defaults
cannot override it. If the menu policy fails validation but the existing
GRUB configuration is valid, the installer keeps it and still updates
Ploader, with a warning that GRUB may remain visible. The independent firmware GRUB entry and
its recovery menu (Esc during GRUB's hidden timeout) remain available.
Legacy BIOS cannot execute an EFI application, so BIOS installations retain
GRUB as their primary bootloader.

The managed picker uses `resolution widescreen` to select 1280×720.
It tries smaller modes within that limit if necessary. If none works,
it keeps the active firmware mode. GRUB also defaults to 1280×720
and uses its own configured fallback list. Ploader scales the
controls with screen height and centre-crops the wallpaper to fill the
display without stretching it. If the picker is invisible, consult
`BootCurrent` in `efibootmgr -v` and enable Ploader's own ESP log temporarily
with `log_level 2` in `EFI/ploader/ploader.conf`. Linux's journal begins too
late to show Ploader's graphical initialization.

Package 1-2 installs the verified, self-signed Ploader v1 release.
For a reusable machine-owned key, see [local EFI signing](installation/installation.md#signing-and-secure-boot).
Use the resumable [Secure Boot setup command](installation/secure-boot.md#one-command-per-machine) for
owner enrollment, signed shim, restricted GRUB and a signed Arch LTS UKI.
Leave Secure Boot off until the enrollment and test boot succeed. On an existing UEFI installation, the
same idempotent bootloader stage can be run directly:

```bash
sudo RICE_TARGET_USER="$(id -un)" \
  bash installation/install-arch-bootloader.sh
```

For offline development with the exact pinned commit already checked out in
a local repository, use `RICE_BOOTLOADER_REPO=file:///absolute/path/to/arch-bootloader`.
The installer verifies that the built package still matches the pinned commit.

## Installer modes

| Command | Intended environment | Effect |
| --- | --- | --- |
| `sudo ./install-rice.sh --chroot` | `arch-chroot`, or a TTY when not chrooted | Chroot preinstall; outside chroot, verify completed work and continue it |
| `./install-rice.sh --user-session` | Logged-in GNOME 48 X11 terminal | Apply personal files, dconf, extensions, editor, and desktop settings |
| `./install-rice.sh --prepare-x11` | Interactive text TTY | Reconcile the snapshot and prepare GNOME 48/X11 |
| `./install-rice.sh --destruct-build` | Interactive text TTY | No backups; retire incompatible packages and rebuild GNOME 48/X11 |

These are the only four public installer modes. Running `install-rice.sh`
without one of them prints help instead of guessing the environment. The
default target user is `ibrahim`; `--target-user NAME` can override it.

`--destruct-build` is deliberately irreversible. It retires installed packages
absent from the 2025-09-21 repositories, except the repository-managed
`arch-rice-bootloader`, atomically replaces the system runtime and GNOME/X11
stack, then reinstalls the repository inventories.
Foreign package records are removed first while their files remain available;
the complete snapshot transaction overwrites runtime files before unowned
foreign files are deleted. This prevents the `libgcc`/`libstdc++` package split
from breaking `sudo`, `systemd`, `kmod`, and `bsdtar` mid-transition. It does
not create configuration, pacman-policy, or keyring backups. It requires the
exact confirmation `DESTROY AND REBUILD` unless
`RICE_DESTRUCT_CONFIRMED=1` is explicitly set.

If an older destructive run was interrupted after the GCC runtime disappeared,
the installer detects it. Because `sudo` is already unusable in that state,
log in directly as root on a TTY (or enter the installation through
`arch-chroot`) and run the same `--destruct-build` command. Root is retained
only for the runtime repair; later user-owned and AUR work still runs as
`ibrahim`.

The separate Arch WSL entry point remains:

```bash
bash scripts/17-wsl.sh
```

Open WebUI is intentionally optional because it downloads models and starts
local services. Run its dedicated numbered stage after the desktop setup:

```bash
bash scripts/11-setup-local-ai-ollama-openwebui.sh
```

The stage uses Ollama, Docker's official Open WebUI container layout, a named
data volume, a persistent secret, the host gateway, and the `/ready` health
endpoint. It does not use the deleted container-entrypoint workaround.

## Installation order

The full desktop path performs these operations in order:

1. Copy every file and directory from `home-dir/` into the target home, with
   source files overwriting matching targets and user read/write ownership.
2. Verify the coherent archive snapshot and GNOME 48.
3. Install official packages, Microsoft VS Code and optional AUR applications.
4. Configure GDM and verify the native GNOME Xorg session.
5. Reconcile themes, terminal files, and permanent configuration paths.
6. Load `configs/dconf/dconf-complete.ini`.
7. Install and apply the authoritative extension inventories.
8. Install the UEFI picker or BIOS GRUB artwork, the account picture,
   wallpapers, and rotator.
9. Restore VS Code settings and extensions.
10. Optionally install Ollama/Open WebUI.
11. Apply stability, power-profile, and final verification stages.

Every entry in `scripts/` has one unique sequence number. `00` is the sourced
runtime library; `01`–`17` are ordered stages; `18` and `19` are compatibility
delegates.

| Number | File | Responsibility |
| --- | --- | --- |
| 00 | `00-common.sh` | Shared users, logging, privilege, session, backup, package, and safety helpers |
| 01 | `01-restore-home-directory.sh` | Overwrite the target home with the captured home tree |
| 02 | `02-pin-gnome-x11.sh` | Configure, reconcile, destructively rebuild, or verify the archive policy |
| 03 | `03-install-packages.sh` | Install official and AUR inventories as the correct user |
| 04 | `04-configure-gnome-x11.sh` | Install/verify Xorg and disable GDM Wayland |
| 05 | `05-restore-themes-and-configs.sh` | Validate copied configuration and Arch-specific paths |
| 06 | `06-setup-terminal.sh` | Install Bash, Fastfetch, fonts, pyenv, and terminal helpers |
| 07 | `07-load-dconf-settings.sh` | Load the complete dconf snapshot and [right-side window controls](docs/window-controls.md) |
| 08 | `08-setup-extensions.sh` | Reconcile extension code and enabled/disabled inventories |
| 09 | `09-setup-bootloader-gdm-wallpaper.sh` | Install Ploader/GRUB, account, and wallpaper assets |
| 10 | `10-setup-vscode.sh` | Restore VS Code, [MacTahoe window controls](configs/vscode/window-controls/README.md) and Nautilus integration |
| 11 | `11-setup-local-ai-ollama-openwebui.sh` | Optional Ollama/Open WebUI installation |
| 12 | `12-system-stability.sh` | Verify snapshot policy and desktop prerequisites |
| 13 | `13-install-power-profiles.sh` | Install the five-mode power menu |
| 14 | `14-finalize-and-verify.sh` | Reconcile extension state and produce the final summary |
| 15 | `15-chroot-preinstall.sh` | Run chroot-safe system work and register first login |
| 16 | `16-user-session-apply.sh` | Orchestrate live GNOME X11 user stages |
| 17 | `17-wsl.sh` | Orchestrate CLI-only Arch WSL stages |
| 18 | `18-install-rice-shell-extensions.sh` | Compatibility delegate to stage 08 |
| 19 | `19-apply-custom-showapps-icon.sh` | Compatibility delegate to stage 08 |

Logs, backups, and reports are written under:

```text
~/.local/state/arch-rice-pack/
```

Destructive mode still writes a log and verification reports, but its backup
directory is disabled.

## GNOME extensions

The desired installation and enablement state is defined only by:

- `configs/extensions/installed.txt`
- `configs/extensions/enabled.txt`

The repository owns three GNOME-48 extensions:

- `arch-style-dock@ib-hussain`
- `rice-top-bar@ib-hussain`
- `start-overlay-in-application-view@Hex_cz`

The dock includes regular and bold tooltip fonts in its own
[assets directory](configs/extensions/arch-style-dock@ib-hussain/assets/LICENSE).
They load in GNOME Shell without changing the desktop font settings.

DING, AppIndicator, User Themes, and the selected stock GNOME extensions come
from the pinned Arch packages. The setup disables and removes stale local
Dash-to-Dock, Ubuntu Dock, Hide Top Bar, `arch-dock-icon`, and earlier dock
implementations. `scripts/19-apply-custom-showapps-icon.sh` remains only as a
compatibility entry point and delegates to the inventory-driven extension
stage; it does not run the deleted icon-patching pipeline.

## Packages

The archived `core` repository requires trusted package signatures. For the
archived `extra` and `multilib` repositories, package signatures are required
but marginal or unknown signer trust is accepted. This weakens signer identity
verification for those repositories; it does not make unknown signers trusted.
Invalid or missing required signatures can still stop installation.

| Inventory | Scope |
| --- | --- |
| `packages/rice-pacman-core.txt` | Official Arch desktop packages translated from Ubuntu coverage |
| `packages/rice-aur-core.txt` | AUR-only desktop packages |
| `packages/wsl-pacman.txt` | CLI-only packages suitable for Arch WSL |

Desktop setup repackages Microsoft's pinned x86-64 VS Code binary with
`packages/archrice-vscode-bin/PKGBUILD`. It verifies the SHA-256 and runs
`code --version` before installation. Existing Code installations are preserved.
To update the pin, refresh the version, URL and SHA-256 from Microsoft's
[stable metadata](https://update.code.visualstudio.com/api/update/linux-deb-x64/stable/0000000000000000000000000000000000000000)
and run `makepkg -si` as a normal user in that directory.

Chrome, preload and yay-bin use individual non-root makepkg runs. Only pacman
resolves dependencies from the configured repositories. Missing dependencies
skip the optional package with a warning. The installer never invokes yay to
resolve other packages. The official base-devel toolchain remains installed.
Run `bash tests/desktop-recipes.sh` to check this behavior.

## Repository layout

```text
assets/          GRUB fallback image, account image, icons, and wallpapers
configs/         bootloader, dconf, extensions, pacman, terminal, and tools
home-dir/        captured home tree copied before every other change
installation/    destructive BIOS/UEFI entry points and shared chroot setup
packages/        official, AUR, and WSL package inventories
scripts/         ordered, reusable installation stages
```

Important files:

- `configs/pacman/pacman-bootstrap.conf` — unblocked archive configuration for
  `pacstrap` and complete `pacman -Syyuu` reconciliation.
- `configs/pacman/pacman.conf` — permanent archive and GNOME guard policy.
- `configs/pacman/verify-x11-snapshot` — package-transaction safety check.
- `configs/dconf/dconf-complete.ini` — complete desktop dconf source.
- `configs/bootloader/ploader.conf` — managed UEFI picker and GRUB chainloader
  policy.

## Verification and recovery

Verify the package/X11 policy:

```bash
bash scripts/02-pin-gnome-x11.sh --verify-only
bash scripts/04-configure-gnome-x11.sh --configure-only
echo "$XDG_SESSION_TYPE"
```

Inspect extension state:

```bash
gnome-extensions list
gnome-extensions list --enabled
```

Inspect installer reports:

```bash
find ~/.local/state/arch-rice-pack/reports -maxdepth 1 -type f -print
```

Inspect the UEFI bootloader and fallback:

```bash
pacman -Q arch-rice-bootloader
sudo efibootmgr
find /boot /boot/efi /efi -path '*/EFI/ploader/ploader_x64.efi' -print 2>/dev/null
find /boot /boot/efi /efi -path '*/EFI/ArchLinux/grubx64.efi' -print 2>/dev/null
```

If a reconciliation was interrupted, boot the Arch ISO, mount the system,
enter `arch-chroot`, ensure GDM is stopped, and rerun:

```bash
cd /home/ibrahim/archRicePack
RICE_TARGET_USER=ibrahim bash scripts/02-pin-gnome-x11.sh --reconcile
```

The reconciliation force-removes `python-brltty` when it is present: that newer
package requires `brltty 6.9.1`, while the selected archive has `brltty 6.7`
and no matching Python binding. The following full transaction downgrades Orca
to its compatible archived version, so this controlled intermediate step is
required for the full archive transaction to resolve.

It also installs and SHA-256 verifies the official keyring from the selected
snapshot before rebuilding pacman's trust database. This allows signatures
made by keys that were valid in 2025 to be checked without disabling package
signature verification. The current keyring is backed up first.

Do not “repair” the system by enabling live mirrors while GNOME remains pinned.
That creates exactly the mixed dependency state the archive policy prevents.

## Local validation for contributors

The obsolete runtime `tests/` directory has been removed. Before committing
script or extension changes, run the repository's static checks:

```bash
bash -n install-rice.sh installation/*.sh scripts/*.sh
sh -n configs/pacman/verify-x11-snapshot
for file in configs/extensions/*/metadata.json; do
    python -m json.tool "$file" >/dev/null
done
git diff --check
```

This repository is intentionally personal and opinionated: it targets
Ibrahim's Arch machine, exact home configuration, GNOME 48, and X11.
