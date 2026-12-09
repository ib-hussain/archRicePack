#!/usr/bin/env bash
# Install and verify the GNOME 48 Xorg session. Wayland is deliberately
# disabled for both GDM and the user desktop in this repository.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

INSTALL_PACKAGES=1
readonly EXPECTED_GNOME_MAJOR="48"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --configure-only)
            INSTALL_PACKAGES=0
            shift
            ;;
        --strict)
            # Retained as a compatibility option. Verification is always strict.
            shift
            ;;
        --help|-h)
            cat <<'USAGE'
Usage: 04-configure-gnome-x11.sh [--configure-only]

Installs the Xorg packages, disables Wayland in GDM, and strictly verifies the
GNOME 48 Xorg session supplied by the pinned Arch snapshot. A missing Xorg
session or any other GNOME major version is always fatal.
USAGE
            exit 0
            ;;
        *)
            fail "Unknown X11-stage option: $1"
            ;;
    esac
done

gnome_major() {
    local version=""

    version="$(pacman -Q gnome-shell 2>/dev/null | awk '{print $2}')" ||
        fail "GNOME Shell is not installed. Run the package stage first."
    version="${version#*:}"
    printf '%s\n' "${version%%.*}"
}

if [[ "$INSTALL_PACKAGES" == "1" ]]; then
    for package_name in \
        xorg-server \
        xorg-xauth \
        xorg-xinit \
        xorg-xrandr \
        xf86-input-libinput
    do
        install_pacman_package "$package_name" ||
            fail "Could not install X11 package: $package_name"
        pacman -Q "$package_name" >/dev/null 2>&1 ||
            fail "Required X11 package is not installed: $package_name"
    done
fi

[[ "$(gnome_major)" == "$EXPECTED_GNOME_MAJOR" ]] ||
    fail "This repository requires GNOME $EXPECTED_GNOME_MAJOR for the dedicated X11 session."

run_root python3 - /etc/gdm/custom.conf <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
output = []
in_daemon = False
daemon_seen = False
setting_written = False

for line in lines:
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        if in_daemon and not setting_written:
            output.append("WaylandEnable=false")
            setting_written = True
        in_daemon = stripped.lower() == "[daemon]"
        daemon_seen = daemon_seen or in_daemon
        output.append(line)
        continue
    key = stripped.lstrip("#").split("=", 1)[0].strip().lower()
    if in_daemon and key == "waylandenable":
        if not setting_written:
            output.append("WaylandEnable=false")
            setting_written = True
        continue
    output.append(line)

if not daemon_seen:
    if output and output[-1] != "":
        output.append("")
    output.extend(["[daemon]", "WaylandEnable=false"])
elif in_daemon and not setting_written:
    output.append("WaylandEnable=false")

path.parent.mkdir(parents=True, exist_ok=True)
path.write_text("\n".join(output).rstrip() + "\n", encoding="utf-8")
PY

if command -v systemctl >/dev/null 2>&1; then
    run_root systemctl enable gdm.service >/dev/null 2>&1 ||
        warn "Could not enable gdm.service in the current environment."
fi

GNOME_XORG_SESSION=""
for candidate in \
    /usr/share/xsessions/gnome-xorg.desktop \
    /usr/share/xsessions/gnome.desktop
do
    if [[ -f "$candidate" ]]; then
        GNOME_XORG_SESSION="$candidate"
        break
    fi
done

[[ -n "$GNOME_XORG_SESSION" ]] ||
    fail "GNOME $EXPECTED_GNOME_MAJOR is installed but its Xorg session definition is missing."

REPORT_DIR="$STATE_DIR/reports"
REPORT_FILE="$REPORT_DIR/x11-$RUN_ID.txt"
if [[ "$EUID" -eq 0 ]]; then
    # This stage also runs in chroot as root; later session stages must be able
    # to create reports in the same directory as the normal desktop user.
    install -d -o "$TARGET_USER" -g "$TARGET_GROUP" "$REPORT_DIR"
else
    mkdir -p -- "$REPORT_DIR"
fi

{
    printf 'required_gnome_major=%s\n' "$EXPECTED_GNOME_MAJOR"
    printf 'installed_gnome_shell=%s\n' "$(pacman -Q gnome-shell | awk '{print $2}')"
    printf 'installed_mutter=%s\n' "$(pacman -Q mutter | awk '{print $2}')"
    printf 'installed_gdm=%s\n' "$(pacman -Q gdm | awk '{print $2}')"
    printf 'gdm_wayland_enabled=false\n'
    printf 'xorg_server=%s\n' "$(command -v Xorg 2>/dev/null || printf unavailable)"
    printf 'gnome_xorg_session=%s\n' "$GNOME_XORG_SESSION"
    printf 'current_session_type=%s\n' "${XDG_SESSION_TYPE:-not-running}"
} >"$REPORT_FILE"

if [[ "$EUID" -eq 0 ]]; then
    chown "$TARGET_USER:$TARGET_GROUP" "$REPORT_FILE"
fi

log "Verified GNOME $EXPECTED_GNOME_MAJOR Xorg session: $GNOME_XORG_SESSION"
if [[ -n "${XDG_SESSION_TYPE:-}" && "$XDG_SESSION_TYPE" != "x11" && "$XDG_SESSION_TYPE" != "tty" ]]; then
    fail "The current desktop is ${XDG_SESSION_TYPE}; log out and select GNOME on Xorg."
fi

log "GNOME X11 configuration complete. Report: $REPORT_FILE"
