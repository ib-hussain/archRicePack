#!/usr/bin/env bash
# Apply every stage that requires Ibrahim's live GNOME X11/DBus session.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_x11_session

log "Starting archRicePack GNOME user-session stage."

STEPS=(
    "01-restore-home-directory.sh"
    "17-trust-desktop-launchers.sh"
    "05-restore-themes-and-configs.sh"
    "06-setup-terminal.sh"
    "07-load-dconf-settings.sh"
    "08-setup-extensions.sh"
    "09-setup-assets-grub-gdm-wallpaper.sh"
    "10-setup-vscode.sh"
    "12-system-stability.sh"
    "13-install-power-profiles.sh"
    "14-finalize-and-verify.sh"
)

for step in "${STEPS[@]}"; do
    log "Running user-session step: $step"
    bash "$REPO_ROOT/scripts/$step"
done

if [[ -f "$HOME/.config/autostart/arch-rice-postlogin.desktop" ]]; then
    mv "$HOME/.config/autostart/arch-rice-postlogin.desktop" "$HOME/.config/autostart/arch-rice-postlogin.desktop.done" || true
fi

log "GNOME user-session stage complete."
log "Recommended: log out/in once, or reboot if icon/theme caches look stale."
