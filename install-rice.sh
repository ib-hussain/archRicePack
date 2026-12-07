#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

MODE="normal"
REQUESTED_TARGET_USER="${RICE_TARGET_USER:-${SUDO_USER:-}}"
if [[ -z "$REQUESTED_TARGET_USER" && "$EUID" -ne 0 ]]; then
    REQUESTED_TARGET_USER="$(id -un)"
fi
ORIGINAL_ARGS=("$@")

while [[ $# -gt 0 ]]; do
    case "$1" in
        --chroot)
            MODE="chroot"
            shift
            ;;
        --user-session|--postlogin|--post-login)
            MODE="user-session"
            shift
            ;;
        --prepare-x11)
            MODE="prepare-x11"
            shift
            ;;
        --target-user)
            REQUESTED_TARGET_USER="${2:?Missing value for --target-user}"
            shift 2
            ;;
        --help|-h)
            cat <<EOF_HELP
archRicePack installer

Usage:
  ./install-rice.sh
      Run the full installer from inside a logged-in GNOME session.

  sudo ./install-rice.sh --chroot --target-user ibrahim
      Run the chroot-safe stage from arch-chroot.
      This installs/copies everything possible and creates a first-login
      autostart entry for GNOME user-session settings.

  ./install-rice.sh --user-session
      Run only the GNOME user-session stage.
      This is normally launched automatically on first GNOME login after chroot.

  ./install-rice.sh --prepare-x11
      From a text TTY or chroot, reconcile the complete system to the coherent
      Arch 2025/09/21 snapshot, install GNOME 48/Xorg, and disable Wayland.

Environment:
  INSTALL_LOCAL_AI=1    Also run the optional Ollama/Open WebUI installer.
  SKIP_LOCAL_AI=1       Force-skip Local AI when invoking its script directly.
EOF_HELP
            exit 0
            ;;
        *)
            printf 'Unknown argument: %s\n' "$1" >&2
            exit 2
            ;;
    esac
done

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ROOT_DIR
[[ -n "$REQUESTED_TARGET_USER" ]] && export RICE_TARGET_USER="$REQUESTED_TARGET_USER"
source "$ROOT_DIR/scripts/00-common.sh"

if [[ "$MODE" != "chroot" && "$EUID" -eq 0 ]]; then
    reexec_as_target_user_if_root "$ROOT_DIR/install-rice.sh" "${ORIGINAL_ARGS[@]}"
fi

log "============================================================"
log "archRicePack installer started"
log "Mode: $MODE"
log "Repository: $ROOT_DIR"
log "Target user: $TARGET_USER"
log "Log file: $LOG_FILE"
log "============================================================"

case "$MODE" in
    chroot)
        if [[ "$EUID" -ne 0 ]]; then
            fail "Chroot mode must be run as root from arch-chroot."
        fi
        bash "$ROOT_DIR/scripts/12-chroot-preinstall.sh" --target-user "$TARGET_USER"
        ;;
    user-session)
        require_x11_session
        bash "$ROOT_DIR/scripts/13-user-session-apply.sh"
        ;;
    prepare-x11)
        bash "$ROOT_DIR/scripts/00-restore-home-directory.sh"
        bash "$ROOT_DIR/scripts/01-pin-gnome-x11.sh" --reconcile
        bash "$ROOT_DIR/scripts/01-install-packages.sh"
        bash "$ROOT_DIR/scripts/06-configure-gnome-x11.sh"
        log "GNOME 48/X11 preparation complete. Reboot, choose GNOME on Xorg, then run ./install-rice.sh."
        ;;
    normal)
        require_x11_session
        bash "$ROOT_DIR/scripts/00-restore-home-directory.sh"
        bash "$ROOT_DIR/scripts/01-pin-gnome-x11.sh" --verify-only
        STEPS=(
            "01-install-packages.sh"
            "06-configure-gnome-x11.sh"
            "02-restore-themes-and-configs.sh"
            "03-setup-terminal.sh"
            "05-load-dconf-settings.sh"
            "04-setup-extensions.sh"
            "07-setup-assets-grub-gdm-wallpaper.sh"
            "09-setup-vscode.sh"
            "10-setup-local-ai-ollama-openwebui.sh"
            "14-system-stability.sh"
            "15-install-power-profiles.sh"
            "08-finalize-and-verify.sh"
        )

        for step in "${STEPS[@]}"; do
            if [[ "$step" == "10-setup-local-ai-ollama-openwebui.sh" &&
                    "${INSTALL_LOCAL_AI:-0}" != "1" ]]; then
                warn "Skipping optional Local AI stage. Set INSTALL_LOCAL_AI=1 to include it."
                continue
            fi

            log "Running $step"
            bash "$ROOT_DIR/scripts/$step"
        done
        ;;
esac

log "============================================================"
log "archRicePack installation stage complete"
log "============================================================"
