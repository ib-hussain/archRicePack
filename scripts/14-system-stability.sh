#!/usr/bin/env bash
# Apply desktop prerequisites within the repository's coherent Arch snapshot.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_x11_session
bash "$SCRIPT_DIR/01-pin-gnome-x11.sh" --verify-only

for package_name in \
    gnome-keyring \
    evolution-data-server \
    at-spi2-core \
    xdg-desktop-portal \
    xdg-desktop-portal-gnome
do
    install_pacman_package "$package_name"
done

git config --global user.name "Ibrahim Hussain"
git config --global user.email "ibrahimbeaconarion@gmail.com"
git config --global init.defaultBranch main
git config --global core.editor nano
git config --global merge.tool vscode
git config --global mergetool.vscode.cmd 'code --wait "$MERGED"'
git config --global push.default simple

log "Desktop prerequisites and Git defaults configured within the GNOME 48 snapshot."
