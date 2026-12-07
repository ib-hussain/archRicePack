# GNOME and X11 status on Arch Linux

## Important upstream limitation

Current Arch Linux ships GNOME 51. Its `gnome-session` package provides the
GNOME Wayland session, but no `gnome-xorg.desktop` session. GNOME disabled the
dedicated X11 session by default in GNOME 49 and later removed it from the
normal distribution path.

Consequently, these are two different configurations:

1. `WaylandEnable=false` in `/etc/gdm/custom.conf` makes the **GDM login
   greeter** use its Xorg backend.
2. A **GNOME Shell desktop on Xorg** additionally requires a GNOME Xorg session
   supplied by GNOME Shell, Mutter, GDM and gnome-session. Current Arch packages
   do not supply that session.

archRicePack will never claim that a Wayland desktop is X11. The X11 stage
installs Xorg compatibility, configures GDM, and writes a report showing whether
a real GNOME Xorg desktop session is available.

## Supported configuration performed by this repository

Run:

```bash
bash scripts/06-configure-gnome-x11.sh
```

It installs:

```text
xorg-server
xorg-xauth
xorg-xinit
xorg-xrandr
xf86-input-libinput
```

It then safely ensures this setting exists under `[daemon]` without replacing
the rest of `/etc/gdm/custom.conf`:

```ini
[daemon]
WaylandEnable=false
```

It also checks these session definitions:

```text
/usr/share/xsessions/gnome-xorg.desktop
/usr/share/xsessions/gnome.desktop
```

Use strict verification when a real GNOME Xorg desktop is mandatory:

```bash
bash scripts/06-configure-gnome-x11.sh --strict
```

Strict mode fails when the installed GNOME packages are Wayland-only.

## Graphics drivers

The generic modesetting driver supplied by `xorg-server` is the preferred
default for most modern Intel and AMD systems. Do not install a legacy DDX
driver merely because of the GPU vendor.

Install a hardware-specific driver only when the machine requires it:

```bash
# AMD legacy/special-case DDX
sudo pacman -S xf86-video-amdgpu

# NVIDIA open-source driver
sudo pacman -S xf86-video-nouveau

# NVIDIA proprietary driver (select the package matching the kernel)
sudo pacman -S nvidia-utils
```

## Verifying the running session

After logging in, run:

```bash
printf '%s\n' "$XDG_SESSION_TYPE"
loginctl show-session "$XDG_SESSION_ID" -p Type
```

A real X11 desktop reports `x11`. `xwayland` processes inside a Wayland GNOME
session do not make the desktop an X11 session.

## Why the repository does not downgrade GNOME automatically

Downgrading GNOME 51 to archived GNOME 48 packages would require downgrading a
large, tightly coupled dependency set and withholding normal Arch upgrades. It
would create an unsupported and increasingly insecure partial-upgrade system.
That operation is intentionally not automated.

References:

- <https://release.gnome.org/49/developers/>
- <https://wiki.archlinux.org/title/GDM#Use_Xorg_backend>
- <https://wiki.archlinux.org/title/Xorg>
- <https://archlinux.org/packages/extra/x86_64/gnome-session/files/>
