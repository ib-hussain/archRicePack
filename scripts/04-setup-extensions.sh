#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_user_session

log "Restoring GNOME Shell extensions."

mkdir -p "$HOME/.local/share/gnome-shell/extensions"
if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete --exclude extension-list.txt \
        "$REPO_ROOT/configs/extensions/" "$HOME/.local/share/gnome-shell/extensions/"
else
    copy_dir_contents "$REPO_ROOT/configs/extensions" "$HOME/.local/share/gnome-shell/extensions"
fi
for ext in "$HOME/.local/share/gnome-shell/extensions/"*; do
    [[ -d "$ext/schemas" ]] || continue
    rm -f -- "$ext/schemas/gschemas.compiled"
    glib-compile-schemas --strict "$ext/schemas" || fail "Invalid extension schema: $ext"
done
for uuid in \
    "arch-dock-icon@ib-hussain" \
    "dash-to-dock@micxgx.gmail.com" \
    "rice-dock@ib-hussain" \
    "hidetopbar@mathieu.bidon.ca"
do
    gnome-extensions disable "$uuid" >/dev/null 2>&1 || true
done
for uuid in \
    "arch-style-dock@ib-hussain" \
    "launch-new-instance@gnome-shell-extensions.gcampax.github.com" \
    "places-menu@gnome-shell-extensions.gcampax.github.com" \
    "start-overlay-in-application-view@Hex_cz" \
    "system-monitor@gnome-shell-extensions.gcampax.github.com" \
    "user-theme@gnome-shell-extensions.gcampax.github.com" \
    "rice-top-bar@ib-hussain"
do
    if gnome-extensions list | grep -qx "$uuid"; then
        gnome-extensions enable "$uuid" || warn "Could not enable extension: $uuid"
    else
        warn "Extension not indexed yet, may appear after logout/login: $uuid"
    fi
done
