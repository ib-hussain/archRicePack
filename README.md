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
./install-rice.sh
```

The normal installer refuses to run from Wayland or an unsupported GNOME
version. If it is launched with `sudo`, user-side stages return to the selected
normal user instead of producing root-owned home files.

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
enter the shared chroot pipeline, install GRUB, and unmount the target. Defaults
can be changed with environment variables:

| Variable | Default | Purpose |
| --- | --- | --- |
| `RICE_INSTALL_DISK` | `/dev/sda` | Whole installation disk |
| `RICE_KERNEL` | `linux-lts` | Arch kernel package |
| `RICE_SWAP_SIZE` | `8G` | Partitioning guidance |
| `RICE_TARGET_USER` | `ibrahim` | Desktop account |
| `RICE_HOSTNAME` | `ibLaptop` | Installed hostname |

Passwords are set interactively in chroot. After the first boot, log into
**GNOME on Xorg**; the one-shot post-login stage applies dconf and extensions.

## Installer modes

| Command | Intended environment | Effect |
| --- | --- | --- |
| `./install-rice.sh` | Logged-in GNOME 48 X11 | Full personal desktop setup |
| `./install-rice.sh --prepare-x11` | TTY or chroot | Full snapshot reconciliation and X11 preparation |
| `sudo ./install-rice.sh --chroot --target-user ibrahim` | `arch-chroot` | System-safe preinstall and first-login registration |
| `./install-rice.sh --user-session` | Logged-in GNOME 48 X11 | Only user-session settings |
| `bash scripts/06-wsl.sh` | Arch WSL | CLI-only WSL package/configuration path |

Open WebUI is intentionally optional because it downloads models and starts
local services. Include it in a normal installation with:

```bash
INSTALL_LOCAL_AI=1 ./install-rice.sh
```

The stage uses Ollama, Docker's official Open WebUI container layout, a named
data volume, a persistent secret, the host gateway, and the `/ready` health
endpoint. It does not use the deleted container-entrypoint workaround.

## Installation order

The full desktop path performs these operations in order:

1. Copy every file and directory from `home-dir/` into the target home, with
   source files overwriting matching targets and user read/write ownership.
2. Verify the coherent archive snapshot and GNOME 48.
3. Install the official and AUR package inventories.
4. Configure GDM and verify the native GNOME Xorg session.
5. Reconcile themes, terminal files, and permanent configuration paths.
6. Load `configs/dconf/dconf-complete.ini`.
7. Install and apply the authoritative extension inventories.
8. Install GRUB artwork, the account picture, wallpapers, and rotator.
9. Restore VS Code settings and extensions.
10. Optionally install Ollama/Open WebUI.
11. Apply stability, power-profile, and final verification stages.

Logs, backups, and reports are written under:

```text
~/.local/state/arch-rice-pack/
```

## GNOME extensions

The desired installation and enablement state is defined only by:

- `configs/extensions/installed.txt`
- `configs/extensions/enabled.txt`

The repository owns three GNOME-48 extensions:

- `arch-style-dock@ib-hussain`
- `rice-top-bar@ib-hussain`
- `start-overlay-in-application-view@Hex_cz`

DING, AppIndicator, User Themes, and the selected stock GNOME extensions come
from the pinned Arch packages. The setup disables and removes stale local
Dash-to-Dock, Ubuntu Dock, Hide Top Bar, `arch-dock-icon`, and earlier dock
implementations. `scripts/11-apply-custom-showapps-icon.sh` remains only as a
compatibility entry point and delegates to the inventory-driven extension
stage; it does not run the deleted icon-patching pipeline.

## Packages

| Inventory | Scope |
| --- | --- |
| `packages/rice-pacman-core.txt` | Official Arch desktop packages translated from Ubuntu coverage |
| `packages/rice-aur-core.txt` | AUR-only desktop packages |
| `packages/wsl-pacman.txt` | CLI-only packages suitable for Arch WSL |

`yay` is bootstrapped and executed as the normal target user. It is never built
as root. Current AUR recipes can eventually stop building against the frozen
archive; AUR failures are reported without corrupting the official package
transaction.

## Repository layout

```text
assets/          GRUB image, account image, icons, and wallpaper collection
configs/         dconf, extensions, pacman policy, terminal, editor, and tools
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
- `scripts/x11-gnome-install.md` — detailed conversion and recovery notes.

## Verification and recovery

Verify the package/X11 policy:

```bash
bash scripts/01-pin-gnome-x11.sh --verify-only
bash scripts/06-configure-gnome-x11.sh --configure-only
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

If a reconciliation was interrupted, boot the Arch ISO, mount the system,
enter `arch-chroot`, ensure GDM is stopped, and rerun:

```bash
cd /home/ibrahim/archRicePack
RICE_TARGET_USER=ibrahim bash scripts/01-pin-gnome-x11.sh --reconcile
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
