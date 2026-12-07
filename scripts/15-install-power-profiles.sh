#!/usr/bin/env bash
# Install the Arch implementation of Ibrahim's five-mode power menu.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_x11_session
require_arch

readonly POWER_SOURCE="$REPO_ROOT/configs/power-menu"
readonly USER_BIN="$TARGET_HOME/.local/bin"
readonly USER_APPS="$TARGET_HOME/.local/share/applications"

for source_name in ib-power-mode ib-power-menu ib-power-menu-launcher ib-power-menu.desktop; do
    [[ -f "$POWER_SOURCE/$source_name" ]] || fail "Missing power menu source: $source_name"
done

for package_name in power-profiles-daemon cpupower brightnessctl zenity; do
    install_pacman_package "$package_name" || fail "Could not install $package_name"
done

run_root systemctl enable --now power-profiles-daemon.service ||
    warn "power-profiles-daemon could not start; hardware-specific modes may be limited."
run_root install -Dm755 "$POWER_SOURCE/ib-power-mode" /usr/local/bin/ib-power-mode
install -Dm755 "$POWER_SOURCE/ib-power-menu" "$USER_BIN/ib-power-menu"
install -Dm755 "$POWER_SOURCE/ib-power-menu-launcher" "$USER_BIN/ib-power-menu-launcher"
install -Dm644 "$POWER_SOURCE/ib-power-menu.desktop" "$USER_APPS/ib-power-menu.desktop"

sudoers_temp="$(make_temp_file)"
register_temp_path "$sudoers_temp"
printf '%s ALL=(root) NOPASSWD: /usr/local/bin/ib-power-mode *\n' "$TARGET_USER" >"$sudoers_temp"
run_root visudo -cf "$sudoers_temp" >/dev/null
run_root install -m440 "$sudoers_temp" /etc/sudoers.d/ib-power-mode

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$USER_APPS"
fi

log "Power profile menu installed. Launch 'Power Mode Switcher' from GNOME."
