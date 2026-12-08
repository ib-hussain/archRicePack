#!/usr/bin/env bash
# Verify the final GNOME theme, keybinding, dock, and extension state.

set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_x11_session

log "Finalising installation."

# Reconcile against the same inventories used by the installation stage. This
# prevents the finaliser from reintroducing an outdated hard-coded subset.
bash "$SCRIPT_DIR/08-setup-extensions.sh" --state-only

nautilus -q >/dev/null 2>&1 || true

log "Verification summary:"
{
    echo "GTK=$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null || echo unavailable)"
    echo "Icons=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null || echo unavailable)"
    echo "Shell=$(gsettings get org.gnome.shell.extensions.user-theme name 2>/dev/null || echo unavailable)"
    echo "Buttons=$(gsettings get org.gnome.desktop.wm.preferences button-layout 2>/dev/null || echo unavailable)"
    echo "Overlay=$(gsettings get org.gnome.mutter overlay-key 2>/dev/null || echo unavailable)"
    echo "Overview=$(gsettings get org.gnome.shell.keybindings toggle-overview 2>/dev/null || echo unavailable)"
    echo "Apps=$(gsettings get org.gnome.shell.keybindings toggle-application-view 2>/dev/null || echo unavailable)"
    echo "Favourites=$(gsettings get org.gnome.shell favorite-apps 2>/dev/null || echo unavailable)"
    # echo "Power=$(powerprofilesctl get 2>/dev/null || echo unavailable)"
    echo
    echo "MacOS dock:"
    dconf dump /org/gnome/shell/extensions/arch-style-dock/ 2>/dev/null || true
    echo
    echo "Enabled extensions:"
    gnome-extensions list --enabled 2>/dev/null || true
} | tee -a "$LOG_FILE"

log "Install finished. Log out and back in. Reboot once if icon/theme cache looks stale."
