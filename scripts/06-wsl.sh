#!/usr/bin/env bash
# Apply the Arch WSL package and user-configuration stages as a normal user.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

main() {
    reexec_as_target_user_if_root "$0" "$@"
    require_regular_user
    require_arch
    if ! is_wsl; then
        fail "The WSL stage was requested outside WSL."
    fi

    export RICE_INSTALL_MODE=wsl
    log "Starting Arch WSL configuration for $TARGET_USER."
    bash "$SCRIPT_DIR/00-restore-home-directory.sh"
    bash "$SCRIPT_DIR/01-install-packages.sh" --mode wsl
    bash "$SCRIPT_DIR/02-restore-themes-and-configs.sh" --mode wsl
    bash "$SCRIPT_DIR/03-setup-terminal.sh"

    git config --global user.name "Ibrahim Hussain"
    git config --global user.email "ibrahimbeaconarion@gmail.com"
    git config --global init.defaultBranch main
    git config --global core.editor nano
    git config --global push.default simple

    log "WSL configuration complete."
    log "After WSL restarts with systemd, Local AI remains optional:"
    log "  bash $SCRIPT_DIR/10-setup-local-ai-ollama-openwebui.sh"
}

if [[ "${RICE_SOURCE_ONLY:-0}" != "1" ]]; then
    main "$@"
fi
