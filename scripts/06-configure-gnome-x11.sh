#!/usr/bin/env bash
# Install the Xorg compatibility stack and configure GDM's display-server
# backend. A dedicated GNOME-on-Xorg desktop is enabled only when the installed
# GNOME packages actually provide one.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-common.sh"

INSTALL_PACKAGES=1
STRICT_X11="${RICE_REQUIRE_GNOME_X11:-0}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --configure-only)
            INSTALL_PACKAGES=0
            shift
            ;;
        --strict)
            STRICT_X11=1
            shift
            ;;
        --help|-h)
            cat <<'USAGE'
Usage: 06-configure-gnome-x11.sh [--configure-only] [--strict]

Installs Arch's Xorg compatibility packages, sets WaylandEnable=false for the
GDM greeter, and reports whether the installed GNOME packages provide a real
GNOME-on-Xorg desktop session.

Current upstream GNOME/Arch packages may be Wayland-only. --strict makes a
missing GNOME Xorg session fatal instead of reporting it as a limitation.
USAGE
            exit 0
            ;;
        *)
            fail "Unknown X11-stage option: $1"
            ;;
    esac
done

if [[ "$INSTALL_PACKAGES" == "1" ]]; then
    for package_name in \
        xorg-server \
        xorg-xauth \
        xorg-xinit \
        xorg-xrandr \
        xf86-input-libinput
    do
        install_pacman_package "$package_name"
    done
fi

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
    if in_daemon and stripped.lstrip("#").split("=", 1)[0].strip().lower() == "waylandenable":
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

REPORT_DIR="$STATE_DIR/reports"
REPORT_FILE="$REPORT_DIR/x11-$RUN_ID.txt"
mkdir -p -- "$REPORT_DIR"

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

{
    printf 'gdm_backend=xorg\n'
    printf 'xorg_server=%s\n' "$(command -v Xorg 2>/dev/null || printf unavailable)"
    printf 'gnome_xorg_session=%s\n' "${GNOME_XORG_SESSION:-unavailable}"
    printf 'current_session_type=%s\n' "${XDG_SESSION_TYPE:-not-running}"
} >"$REPORT_FILE"

if [[ -z "$GNOME_XORG_SESSION" ]]; then
    warn "The installed GNOME packages do not provide a GNOME-on-Xorg session."
    warn "GDM's greeter is configured for Xorg, but the GNOME desktop remains Wayland-only."
    warn "Report: $REPORT_FILE"
    [[ "$STRICT_X11" == "0" ]] ||
        fail "A real GNOME Xorg session was required but is unavailable."
else
    log "GNOME Xorg session found: $GNOME_XORG_SESSION"
    if [[ -n "${XDG_SESSION_TYPE:-}" && "$XDG_SESSION_TYPE" != "x11" ]]; then
        warn "Log out and select the GNOME Xorg session before running desktop stages."
    fi
fi

log "GDM/Xorg compatibility configuration complete. Report: $REPORT_FILE"
