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
    # Create every shared state level explicitly. GNU install only guarantees
    # the requested owner on named destinations, so an implicit intermediate
    # "backups" directory can otherwise remain root-owned and block the user
    # subprocess from creating its run directory.
    install -d -o "$TARGET_USER" -g "$TARGET_GROUP" \
        "$TARGET_HOME/.local" "$USER_STATE_HOME" "$STATE_DIR" "$LOG_DIR"
    if [[ "${RICE_DISABLE_BACKUPS:-0}" != "1" ]]; then
        install -d -o "$TARGET_USER" -g "$TARGET_GROUP" \
            "$STATE_DIR/backups" "$BACKUP_ROOT"
    fi
else
    mkdir -p -- "$LOG_DIR"
    [[ "${RICE_DISABLE_BACKUPS:-0}" == "1" ]] || mkdir -p -- "$BACKUP_ROOT"
fi
LOG_FILE="${LOG_FILE:-$LOG_DIR/install-$RUN_ID.log}"

if [[ "$EUID" -eq 0 ]]; then
    touch -- "$LOG_FILE"
    chown "$TARGET_USER:$TARGET_GROUP" "$LOG_FILE"
    chmod u+rw,go+r "$LOG_FILE"
else
    touch -- "$LOG_FILE"
fi

export REPO_ROOT PROJECT_NAME RUN_ID TARGET_USER TARGET_GROUP TARGET_HOME
export STATE_DIR LOG_DIR BACKUP_ROOT LOG_FILE
export RICE_TARGET_USER="$TARGET_USER" RICE_TARGET_HOME="$TARGET_HOME"
export RICE_RUN_ID="$RUN_ID" RICE_BACKUP_ROOT="$BACKUP_ROOT"

timestamp() { date '+%Y-%m-%d %H:%M:%S'; }
log() { printf '%s [INFO] %s\n' "$(timestamp)" "$*" | tee -a "$LOG_FILE"; }
warn() { printf '%s [WARN] %s\n' "$(timestamp)" "$*" | tee -a "$LOG_FILE" >&2; }
fail() { printf '%s [ERROR] %s\n' "$(timestamp)" "$*" | tee -a "$LOG_FILE" >&2; exit 1; }

on_error() {
    local status="$1"
    local line="$2"
    local failed_command="$3"

    warn "Command failed with status $status at line $line: $failed_command"
    return "$status"
}

trap 'on_error "$?" "$LINENO" "$BASH_COMMAND"' ERR

declare -a RICE_TEMP_PATHS=()

register_temp_path() {
    local path="$1"
    [[ -n "$path" ]] && RICE_TEMP_PATHS+=("$path")
}

cleanup_temp_paths() {
    local path=""
    local temp_root="${TMPDIR:-/tmp}"

    for path in "${RICE_TEMP_PATHS[@]}"; do
        [[ -n "$path" ]] || continue
        case "$path" in
            "$temp_root"/archRicePack.* | /tmp/archRicePack.*)
                rm -rf -- "$path"
                ;;
            *)
                warn "Refusing to remove unexpected temporary path: $path"
                ;;
        esac
    done
}

trap cleanup_temp_paths EXIT

make_temp_dir() { mktemp -d "${TMPDIR:-/tmp}/archRicePack.XXXXXX"; }
make_temp_file() { mktemp "${TMPDIR:-/tmp}/archRicePack.XXXXXX"; }

run_root() {
    (($# > 0)) || return 64
    if [[ "$EUID" -eq 0 ]]; then
        command "$@"
    else
        command -v sudo >/dev/null 2>&1 || fail "sudo is required for: $*"
        command sudo -- "$@"
        # this line has always had its errors and its still problematic
    fi
}

as_target_user() {
    if [[ "$EUID" -eq 0 ]]; then
        runuser -u "$TARGET_USER" -- env -C "$REPO_ROOT" \
            HOME="$TARGET_HOME" USER="$TARGET_USER" LOGNAME="$TARGET_USER" \
            PATH="/usr/local/sbin:/usr/local/bin:/usr/bin:/bin:$TARGET_HOME/.local/bin" \
            ROOT_DIR="$REPO_ROOT" REPO_ROOT="$REPO_ROOT" \
            RICE_TARGET_USER="$TARGET_USER" RICE_TARGET_HOME="$TARGET_HOME" \
            RICE_RUN_ID="$RUN_ID" RICE_BACKUP_ROOT="$BACKUP_ROOT" \
            RICE_DISABLE_BACKUPS="${RICE_DISABLE_BACKUPS:-0}" \
            LOG_FILE="$LOG_FILE" "$@"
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
    exec runuser -u "$TARGET_USER" -- env -C "$(dirname -- "$script_path")" \
        HOME="$TARGET_HOME" USER="$TARGET_USER" LOGNAME="$TARGET_USER" \
        XDG_RUNTIME_DIR="$runtime_dir" DBUS_SESSION_BUS_ADDRESS="$bus_address" \
        ROOT_DIR="$REPO_ROOT" REPO_ROOT="$REPO_ROOT" \
        RICE_TARGET_USER="$TARGET_USER" RICE_TARGET_HOME="$TARGET_HOME" \
        RICE_RUN_ID="$RUN_ID" RICE_BACKUP_ROOT="$BACKUP_ROOT" \
        RICE_DISABLE_BACKUPS="${RICE_DISABLE_BACKUPS:-0}" \
        LOG_FILE="$LOG_FILE" \
        bash "$script_path" "$@"
}

require_normal_user() {
    [[ "$EUID" -ne 0 ]] || fail "This stage must run as $TARGET_USER, not root."
    [[ "$(id -un)" == "$TARGET_USER" ]] ||
        fail "Current user $(id -un) does not match target user $TARGET_USER."
}

require_regular_user() { require_normal_user; }

have_user_session() {
    [[ "$EUID" -ne 0 && -n "${DBUS_SESSION_BUS_ADDRESS:-}" && -n "${XDG_RUNTIME_DIR:-}" ]]
}

require_user_session() {
    require_normal_user
    have_user_session || fail "GNOME session variables are missing. Log into GNOME and run from a terminal."
}

require_x11_session() {
    require_user_session
    [[ "${XDG_SESSION_TYPE:-}" == "x11" ]] ||
        fail "A GNOME X11 session is required; current session type is '${XDG_SESSION_TYPE:-unknown}'."
}

require_gnome_session() {
    require_x11_session
    command -v gsettings >/dev/null 2>&1 ||
        fail "gsettings is unavailable. Run the package stage first."
    command -v gnome-extensions >/dev/null 2>&1 ||
        fail "gnome-extensions is unavailable. Run the package stage first."
}

is_chroot() {
    if command -v systemd-detect-virt >/dev/null 2>&1 &&
            systemd-detect-virt --chroot --quiet 2>/dev/null; then
        return 0
    fi

    # In a chroot, /proc/1/root points at the host root while / points at the
    # new root. Comparing device/inode pairs provides a portable fallback.
    [[ -r /proc/1/root/. ]] || return 1
    [[ "$(stat -Lc '%d:%i' / 2>/dev/null)" != \
       "$(stat -Lc '%d:%i' /proc/1/root/. 2>/dev/null)" ]]
}

require_tty_context() {
    case "${XDG_SESSION_TYPE:-tty}" in
        tty) ;;
        *) fail "This mode must run from a text TTY, not a ${XDG_SESSION_TYPE} session." ;;
    esac
    [[ -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]] ||
        fail "A graphical display is active. Switch to a text TTY before running this mode."
    [[ -t 0 ]] || fail "This mode requires an interactive text TTY."
}

is_wsl() {
    [[ -n "${WSL_INTEROP:-}" || -n "${WSL_DISTRO_NAME:-}" ]] ||
        grep -qiE '(microsoft|wsl)' \
            /proc/sys/kernel/osrelease /proc/version 2>/dev/null
}

have_systemd() {
    [[ "$(ps -p 1 -o comm= 2>/dev/null | tr -d '[:space:]')" == "systemd" ]]
}

require_arch() {
    local distro_id=""
    local distro_like=""

    [[ -r /etc/os-release ]] || fail "/etc/os-release is unavailable."
    # shellcheck disable=SC1091
    source /etc/os-release
    distro_id="${ID:-}"
    distro_like="${ID_LIKE:-}"
    if [[ "$distro_id" != "arch" && " $distro_like " != *" arch "* ]]; then
        if [[ "${ALLOW_UNSUPPORTED_DISTRO:-0}" == "1" ]]; then
            warn "Unsupported distribution '$distro_id' allowed by ALLOW_UNSUPPORTED_DISTRO=1."
        else
            fail "This installer targets Arch Linux; detected '${PRETTY_NAME:-$distro_id}'."
        fi
    fi
}

require_command() {
    command -v "$1" >/dev/null 2>&1 ||
        fail "Required command is unavailable: $1"
}

assert_repo_path() {
    local relative_path="$1"
    [[ -e "$REPO_ROOT/$relative_path" ]] ||
        fail "Required repository path is missing: $relative_path"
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
    if [[ "${RICE_DISABLE_BACKUPS:-0}" == "1" ]]; then
        log "Destructive mode: backup disabled for $path"
        return 0
    fi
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
    local src="$1" dest="$2" mode="${3:-}"
    [[ -f "$src" ]] || { warn "File missing, skipped: $src"; return 0; }
    mkdir -p -- "$(dirname -- "$dest")"
    cp -a -- "$src" "$dest"
    [[ -z "$mode" ]] || chmod "$mode" "$dest"
    log "Copied $src -> $dest"
}

safe_chown_target() {
    local path="$1"
    [[ -e "$path" || -L "$path" ]] || return 0
    if [[ "$EUID" -eq 0 ]]; then
        chown -R "$TARGET_USER:$TARGET_GROUP" "$path"
    fi
}

find_desktop_file() {
    local desktop_id=""
    local directory=""

    for desktop_id in "$@"; do
        for directory in \
            "$TARGET_HOME/.local/share/applications" \
            /usr/local/share/applications \
            /usr/share/applications
        do
            if [[ -f "$directory/$desktop_id" ]]; then
                printf '%s\n' "$directory/$desktop_id"
                return 0
            fi
        done
    done
    return 1
}

download_file() {
    local url="$1"
    local destination="$2"

    if command -v curl >/dev/null 2>&1; then
        curl --fail --location --show-error --silent \
            --retry 3 --retry-all-errors --connect-timeout 20 \
            --output "$destination" "$url"
    elif command -v wget >/dev/null 2>&1; then
        wget --tries=3 --timeout=20 --output-document="$destination" "$url"
    else
        fail "Neither curl nor wget is available for downloading $url."
    fi
    [[ -s "$destination" ]] || fail "Downloaded file is empty: $url"
}

verify_sha256() {
    local file="$1"
    local expected="${2#sha256:}"
    local actual=""

    [[ "$expected" =~ ^[[:xdigit:]]{64}$ ]] ||
        fail "No valid SHA-256 digest was supplied for $file."
    actual="$(sha256sum "$file" | awk '{print $1}')"
    [[ "${actual,,}" == "${expected,,}" ]] ||
        fail "SHA-256 verification failed for $(basename -- "$file")."
}

font_family_available() {
    local expected_family="$1"
    local font_families=""

    command -v fc-list >/dev/null 2>&1 || return 1
    font_families="$(fc-list : family 2>/dev/null)" || return 1
    grep -F -i -m 1 -- "$expected_family" <<<"$font_families" >/dev/null
}

wait_for_url() {
    local url="$1"
    local attempts="${2:-60}"
    local pause_seconds="${3:-2}"
    local attempt=""

    for ((attempt = 1; attempt <= attempts; attempt++)); do
        if curl -fsS --max-time 3 "$url" >/dev/null 2>&1; then
            return 0
        fi
        sleep "$pause_seconds"
    done
    return 1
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
