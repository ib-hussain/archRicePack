#!/usr/bin/env bash
# Public entry point for the four supported archRicePack installation modes.

set -Eeuo pipefail
IFS=$'\n\t'

MODE=""
REQUESTED_TARGET_USER="${RICE_TARGET_USER:-${SUDO_USER:-ibrahim}}"
ORIGINAL_ARGS=("$@")

usage() {
    cat <<'USAGE'
archRicePack installer

Usage (choose exactly one mode):
  sudo ./install-rice.sh --chroot
      In arch-chroot: perform the system install and schedule the first-login
      user stage. Outside chroot: run from a TTY, verify completed work, and
      continue only the missing system preparation. Target user: ibrahim.

  ./install-rice.sh --user-session
      Run user configuration from a terminal inside GNOME on Xorg. This mode
      refuses a TTY, Wayland, root, or a session without the user DBus bus.

  ./install-rice.sh --prepare-x11
      From a text TTY, reconcile the system to the pinned Arch snapshot,
      install GNOME 48/Xorg, disable Wayland, and prepare the desktop.

  ./install-rice.sh --destruct-build
      From a text TTY, make no backups, delete packages outside the pinned
      snapshot, remove the old GNOME/X11 layer, and rebuild the required stack.

Optional:
  --target-user NAME         Override the default target user (ibrahim).
  RICE_DESTRUCT_CONFIRMED=1  Skip the destructive confirmation prompt.
USAGE
}

select_mode() {
    local selected="$1"
    [[ -z "$MODE" ]] || {
        printf 'Choose exactly one installer mode; %s and %s cannot be combined.\n' \
            "$MODE" "$selected" >&2
        exit 2
    }
    MODE="$selected"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --chroot) select_mode chroot; shift ;;
        --user-session) select_mode user-session; shift ;;
        --prepare-x11) select_mode prepare-x11; shift ;;
        --destruct-build)
            select_mode destruct-build
            export RICE_DISABLE_BACKUPS=1
            shift
            ;;
        --target-user)
            REQUESTED_TARGET_USER="${2:?Missing value for --target-user}"
            shift 2
            ;;
        --help|-h) usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
done

[[ -n "$MODE" ]] || { usage >&2; exit 2; }

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export ROOT_DIR RICE_TARGET_USER="$REQUESTED_TARGET_USER"
# shellcheck source=scripts/00-common.sh
source "$ROOT_DIR/scripts/00-common.sh"

if [[ "$EUID" -eq 0 ]]; then
    if [[ "$MODE" != "chroot" ]] || ! is_chroot; then
        reexec_as_target_user_if_root "$ROOT_DIR/install-rice.sh" "${ORIGINAL_ARGS[@]}"
    fi
fi

log "============================================================"
log "archRicePack installer started"
log "Mode: $MODE"
log "Repository: $ROOT_DIR"
log "Target user: $TARGET_USER"
log "Log file: $LOG_FILE"
log "============================================================"

run_tty_build() {
    local policy_mode="$1"

    require_tty_context
    log "Restoring the captured home directory before system changes."
    bash "$ROOT_DIR/scripts/01-restore-home-directory.sh"

    if [[ "$policy_mode" == "continue" ]]; then
        if bash "$ROOT_DIR/scripts/02-pin-gnome-x11.sh" --verify-only; then
            log "Pinned GNOME/X11 policy is already complete; continuing with package verification."
        else
            log "Pinned policy is incomplete; reconciling the existing installation."
            bash "$ROOT_DIR/scripts/02-pin-gnome-x11.sh" --reconcile
        fi
    else
        bash "$ROOT_DIR/scripts/02-pin-gnome-x11.sh" "$policy_mode"
    fi

    bash "$ROOT_DIR/scripts/03-install-packages.sh" --mode desktop
    bash "$ROOT_DIR/scripts/04-configure-gnome-x11.sh"
}

confirm_destruction() {
    local answer=""
    [[ "${RICE_DESTRUCT_CONFIRMED:-0}" == "1" ]] && return 0
    printf '\nWARNING: this deletes non-snapshot packages and the installed GNOME/X11 layer.\n' >&2
    printf 'No package or configuration backup will be created.\n' >&2
    printf 'Type DESTROY AND REBUILD to continue: ' >&2
    IFS= read -r answer
    [[ "$answer" == "DESTROY AND REBUILD" ]] || fail "Destructive build cancelled."
}

case "$MODE" in
    chroot)
        if is_chroot; then
            [[ "$EUID" -eq 0 ]] || fail "Inside arch-chroot, --chroot must run as root."
            bash "$ROOT_DIR/scripts/15-chroot-preinstall.sh" --target-user "$TARGET_USER"
        else
            run_tty_build continue
            log "Non-chroot continuation complete. Reboot and select GNOME on Xorg."
        fi
        ;;
    user-session)
        require_x11_session
        bash "$ROOT_DIR/scripts/16-user-session-apply.sh"
        ;;
    prepare-x11)
        run_tty_build --reconcile
        log "GNOME 48/X11 preparation complete. Reboot, select GNOME on Xorg, then run --user-session."
        ;;
    destruct-build)
        require_tty_context
        confirm_destruction
        run_tty_build --destructive-reconcile
        log "Destructive GNOME 48/X11 rebuild complete. Reboot, select GNOME on Xorg, then run --user-session."
        ;;
esac

log "============================================================"
log "archRicePack installation stage complete"
log "============================================================"
