#!/usr/bin/env bash
# Shared runtime helpers for archRicePack.

set -Eeuo pipefail
IFS=$'\n\t'
umask 022

if [[ -n "${ARCH_RICE_COMMON_LOADED:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi
readonly ARCH_RICE_COMMON_LOADED=1

COMMON_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${ROOT_DIR:-$(cd -- "$COMMON_SCRIPT_DIR/.." && pwd)}"
PROJECT_NAME="archRicePack"
RUN_ID="${RICE_RUN_ID:-$(date +%Y%m%d-%H%M%S)-$$}"

detect_target_user() {
    local candidate="${RICE_TARGET_USER:-${TARGET_USER:-}}"

    if [[ -z "$candidate" && "$EUID" -ne 0 ]]; then
        candidate="$(id -un)"
    elif [[ -z "$candidate" && -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
        candidate="$SUDO_USER"
    elif [[ -z "$candidate" ]] && id ibrahim >/dev/null 2>&1; then
        candidate="ibrahim"
    fi

    if [[ -z "$candidate" || "$candidate" == "root" ]] || ! id "$candidate" >/dev/null 2>&1; then
        printf 'Unable to determine a normal target user. Set RICE_TARGET_USER.\n' >&2
        return 1
    fi
    printf '%s\n' "$candidate"
}

TARGET_USER="$(detect_target_user)"
TARGET_GROUP="$(id -gn "$TARGET_USER")"
TARGET_HOME="$(getent passwd "$TARGET_USER" | awk -F: 'NR == 1 {print $6}')"
[[ -n "$TARGET_HOME" && "$TARGET_HOME" == /* ]] || {
    printf 'Unable to determine the home directory for %s.\n' "$TARGET_USER" >&2
    exit 1
}

if [[ "$EUID" -ne 0 && "$(id -un)" == "$TARGET_USER" ]]; then
    USER_STATE_HOME="${XDG_STATE_HOME:-$TARGET_HOME/.local/state}"
else
    USER_STATE_HOME="$TARGET_HOME/.local/state"
fi
STATE_DIR="$USER_STATE_HOME/arch-rice-pack"
LOG_DIR="$STATE_DIR/logs"
BACKUP_ROOT="${RICE_BACKUP_ROOT:-$STATE_DIR/backups/$RUN_ID}"

if [[ "$EUID" -eq 0 ]]; then
    install -d -o "$TARGET_USER" -g "$TARGET_GROUP" "$LOG_DIR" "$BACKUP_ROOT"
else
    mkdir -p -- "$LOG_DIR" "$BACKUP_ROOT"
fi
LOG_FILE="${LOG_FILE:-$LOG_DIR/install-$RUN_ID.log}"

export REPO_ROOT PROJECT_NAME RUN_ID TARGET_USER TARGET_GROUP TARGET_HOME
export STATE_DIR LOG_DIR BACKUP_ROOT LOG_FILE
export RICE_TARGET_USER="$TARGET_USER" RICE_TARGET_HOME="$TARGET_HOME"

timestamp() { date '+%Y-%m-%d %H:%M:%S'; }
log() { printf '%s [INFO] %s\n' "$(timestamp)" "$*" | tee -a "$LOG_FILE"; }
warn() { printf '%s [WARN] %s\n' "$(timestamp)" "$*" | tee -a "$LOG_FILE" >&2; }
fail() { printf '%s [ERROR] %s\n' "$(timestamp)" "$*" | tee -a "$LOG_FILE" >&2; exit 1; }

run_root() {
    (($# > 0)) || return 64
    if [[ "$EUID" -eq 0 ]]; then
        command "$@"
    else
        command -v sudo >/dev/null 2>&1 || fail "sudo is required for: $*"
        command sudo -- "$@"
    fi
}

as_target_user() {
    if [[ "$EUID" -eq 0 ]]; then
        runuser -u "$TARGET_USER" -- env \
            HOME="$TARGET_HOME" USER="$TARGET_USER" LOGNAME="$TARGET_USER" \
            PATH="/usr/local/sbin:/usr/local/bin:/usr/bin:/bin:$TARGET_HOME/.local/bin" \
            RICE_TARGET_USER="$TARGET_USER" "$@"
    else
        "$@"
    fi
}

reexec_as_target_user_if_root() {
    local script_path="$1"
    shift
    [[ "$EUID" -eq 0 ]] || return 0

    local uid runtime_dir bus_address
    uid="$(id -u "$TARGET_USER")"
    runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$uid}"
    bus_address="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$runtime_dir/bus}"
    log "Re-running $(basename -- "$script_path") as $TARGET_USER instead of root."
    exec runuser -u "$TARGET_USER" -- env \
        HOME="$TARGET_HOME" USER="$TARGET_USER" LOGNAME="$TARGET_USER" \
        XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$bus_address" \
        RICE_TARGET_USER="$TARGET_USER" RICE_RUN_ID="$RUN_ID" \
        bash "$script_path" "$@"
}

require_normal_user() {
    [[ "$EUID" -ne 0 ]] || fail "This stage must run as $TARGET_USER, not root."
    [[ "$(id -un)" == "$TARGET_USER" ]] ||
        fail "Current user $(id -un) does not match target user $TARGET_USER."
}

have_user_session() {
    [[ "$EUID" -ne 0 && -n "${DBUS_SESSION_BUS_ADDRESS:-}" && -n "${XDG_RUNTIME_DIR:-}" ]]
}

require_user_session() {
    require_normal_user
    have_user_session || fail "GNOME session variables are missing. Log into GNOME and run from a terminal."
}

schema_exists() { gsettings list-schemas 2>/dev/null | grep -Fqx -- "$1"; }

schema_key_exists() {
    local schema="$1" key="$2"
    schema_exists "$schema" || return 1
    gsettings list-keys "$schema" 2>/dev/null | grep -Fqx -- "$key"
}

gs_set() {
    local schema="$1" key="$2" value="$3"
    if schema_key_exists "$schema" "$key"; then
        if gsettings set "$schema" "$key" "$value" 2>>"$LOG_FILE"; then
            log "Set $schema $key."
        else
            warn "Could not set $schema $key."
        fi
    else
        warn "Missing gsettings key: $schema $key"
    fi
}

dconf_write() {
    local path="$1" value="$2"
    dconf write "$path" "$value" 2>>"$LOG_FILE" || warn "Could not write dconf key: $path"
}

backup_path() {
    local path="$1" relative=""
    [[ -e "$path" || -L "$path" ]] || return 0
    case "$path" in
        "$TARGET_HOME"/*) relative="${path#"$TARGET_HOME"/}" ;;
        *) relative="external/${path#/}" ;;
    esac
    mkdir -p -- "$BACKUP_ROOT/$(dirname -- "$relative")"
    cp -a -- "$path" "$BACKUP_ROOT/$relative"
    log "Backed up $path to $BACKUP_ROOT/$relative"
}

copy_dir_contents() {
    local src="$1" dest="$2"
    [[ -d "$src" ]] || { warn "Directory missing, skipped: $src"; return 0; }
    mkdir -p -- "$dest"
    cp -a -- "$src"/. "$dest"/
    log "Copied $src -> $dest"
}

copy_file() {
    local src="$1" dest="$2"
    [[ -f "$src" ]] || { warn "File missing, skipped: $src"; return 0; }
    mkdir -p -- "$(dirname -- "$dest")"
    cp -a -- "$src" "$dest"
    log "Copied $src -> $dest"
}

install_pacman_package() {
    local package_name="$1"
    [[ -n "$package_name" ]] || return 0
    if pacman -Qq "$package_name" >/dev/null 2>&1; then
        return 0
    fi
    run_root pacman -S --needed --noconfirm "$package_name" || {
        warn "pacman failed for package: $package_name"
        [[ "${STRICT_PACKAGES:-0}" != "1" ]]
    }
}

ensure_yay() {
    if as_target_user bash -lc 'command -v yay >/dev/null 2>&1'; then
        log "yay is already installed."
        return 0
    fi

    log "Bootstrapping yay as the non-root user $TARGET_USER."
    run_root pacman -S --needed --noconfirm git base-devel sudo || {
        warn "Could not install yay build prerequisites."
        return 1
    }

    local build_parent="$TARGET_HOME/.cache/rice-aur-builds"
    local build_dir="$build_parent/yay-bin"
    run_root install -d -o "$TARGET_USER" -g "$TARGET_GROUP" "$build_parent"
    run_root rm -rf -- "$build_dir"
    as_target_user git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$build_dir" || {
        warn "Could not clone yay-bin from the AUR."
        return 1
    }
    as_target_user bash -lc "cd '$build_dir' && MAKEFLAGS='-j$(nproc)' makepkg -si --needed --noconfirm" || {
        warn "Could not build/install yay-bin."
        return 1
    }
    as_target_user bash -lc 'command -v yay >/dev/null 2>&1'
}

install_aur_package() {
    local package_name="$1"
    [[ -n "$package_name" ]] || return 0
    if pacman -Qq "$package_name" >/dev/null 2>&1; then
        log "AUR package already installed: $package_name"
        return 0
    fi
    if ! ensure_yay; then
        warn "Skipping AUR package because yay is unavailable: $package_name"
        [[ "${STRICT_AUR:-0}" != "1" ]]
        return
    fi
    if ! as_target_user yay -S --needed --noconfirm "$package_name"; then
        warn "yay failed for package: $package_name"
        [[ "${STRICT_AUR:-0}" != "1" ]]
    fi
}
