# GNOME 48 on X11 policy

archRicePack deliberately targets a native GNOME-on-Xorg desktop. It does not
use a Wayland GNOME session with Xwayland applications and does not describe an
Xorg-backed GDM greeter as an X11 desktop.

## Why GNOME 48

GNOME 49 disabled the dedicated X11 session by default in GDM, GNOME Session,
Mutter and GNOME Shell. GNOME 48 is therefore the newest normal GNOME release
that satisfies this repository's X11 requirement.

Arch moved from GNOME Shell 48.5 to 49.0 on 22 September 2025. The repository
uses the complete Arch Linux Archive snapshot from **21 September 2025**, which
contains:

| Component | Snapshot version |
| --- | --- |
| GNOME Shell | 48.5 |
| Mutter | 48.5 |
| GDM | 48.0 |
| GNOME Session | 48.0 |
| GNOME Shell Extensions | 48.3 |

## Coherent snapshot, not a partial upgrade

Freezing only `gnome-shell` and `mutter` while continuing to upgrade the rest
of Arch is unsupported. Shared libraries and GNOME components are rebuilt
together. This repository therefore points `core`, `extra`, and `multilib` to
one date in `configs/pacman/pacman.conf`.

`IgnorePkg` and `IgnoreGroup` are extra guardrails requested for the desktop
stack. The dated repositories are the mechanism that keeps the system
internally consistent. A pacman pre-transaction hook refuses package changes
if any repository is moved away from the expected snapshot.

## Fresh installation

Use the BIOS or UEFI installer in `installation/`. Both pass
`configs/pacman/pacman-bootstrap.conf` to `pacstrap`, so the base system and
GNOME desktop come from the same date. Chroot mode then installs the permanent
policy and verifies GNOME 48 before first login.

## Converting an existing Arch installation

Do not downgrade GNOME while a graphical GNOME session is running.

1. Switch to a text TTY with `Ctrl+Alt+F3` and log in.
2. Stop the display manager:

   ```bash
   sudo systemctl isolate multi-user.target
   ```

3. From the repository, run:

   ```bash
   ./install-rice.sh --prepare-x11
   ```

4. Reboot, select **GNOME on Xorg** in GDM, and run the user-session stage:

   ```bash
   ./install-rice.sh --user-session
   ```

The preparation stage performs a full `pacman -Syyuu` against the dated
snapshot. It will not proceed from a running graphical session.

During this conversion, the stage also force-removes `python-brltty` if it is
installed. Current Arch shipped `python-brltty 6.9.1`, but the chosen archive
contains `brltty 6.7` and no matching Python binding. Current Orca depends on
the newer binding, while archived Orca 48.6 depends directly on archived
`brltty`; the short controlled removal allows the next complete transaction to
downgrade the pair together. The binding is not required by this rice.

If an existing machine still has unsatisfied dependencies or packages that do
not exist in the snapshot, use the explicitly destructive TTY path instead:

```bash
./install-rice.sh --destruct-build
```

It creates no backups. After confirmation, it retires every package absent
from the snapshot without deleting its runtime files first, then atomically
replaces the runtime and GNOME/X11 packages from the pinned repositories.
Unowned files from retired packages are deleted only after the complete
snapshot transaction succeeds.

### Interrupted destructive transition

Older revisions physically removed current Arch's split `libgcc` and
`libstdc++` packages before the 2025 snapshot's combined `gcc-libs` package was
installed. That leaves `sudo`, `systemd`, `kmod`, and `bsdtar` unable to start.
The current installer detects those missing libraries and can repair them, but
it must be launched directly as root because `sudo` is already broken:

```bash
cd /home/ibrahim/archRicePack
./install-rice.sh --destruct-build --target-user ibrahim
```

Use a root TTY login or `arch-chroot`; do not prefix this recovery invocation
with `sudo`.

Before any package downgrade, the stage installs the pinned
`archlinux-keyring 20250807.1-1` package from the same snapshot, verifies its
SHA-256 digest, backs up the current pacman keyring, and rebuilds pacman's trust
database from that archived official keyring. This is necessary because newer
keyrings can disable packager keys that validly signed historical packages.
Package signature verification is never disabled.

## Verification

The X11 stage requires GNOME major version 48, writes `WaylandEnable=false`
under `[daemon]` in `/etc/gdm/custom.conf`, and requires an installed GNOME
Xorg session definition. After login:

```bash
printf '%s\n' "$XDG_SESSION_TYPE"
loginctl show-session "$XDG_SESSION_ID" -p Type
```

Both must identify the desktop as `x11`. All GNOME user-session stages fail
closed when run under Wayland.

## Maintenance consequence

This is a deliberately frozen Arch snapshot. It does not receive later Arch
security fixes or current official-package updates, and current AUR recipes may
eventually stop building against it. That is the cost of retaining the native
GNOME 48 X11 session after Arch moved on. Moving to a newer snapshot requires a
new, tested X11-capable desktop strategy; simply changing the mirror or removing
one `IgnorePkg` entry is not supported.

References:

- <https://release.gnome.org/49/developers/>
- <https://wiki.archlinux.org/title/Arch_Linux_Archive>
- <https://wiki.archlinux.org/title/System_maintenance#Partial_upgrades_are_unsupported>
- <https://man.archlinux.org/man/pacman.conf.5>
