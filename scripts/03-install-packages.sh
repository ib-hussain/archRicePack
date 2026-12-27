#!/usr/bin/env bash
# Install the curated official and AUR package inventories without duplicates
# or root-owned AUR builds.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

INSTALL_MODE="${RICE_INSTALL_MODE:-auto}"

usage() {
    cat <<'USAGE'
Usage: 03-install-packages.sh [--mode auto|desktop|wsl]

Desktop mode uses packages/rice-pacman-core.txt and requires the GNOME 48/X11
snapshot policy. WSL mode uses only packages/wsl-pacman.txt and never installs
desktop, kernel, bootloader, display-server, or AUR packages.
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)
            INSTALL_MODE="${2:?Missing value for --mode}"
            shift 2
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            fail "Unknown package-stage option: $1"
            ;;
    esac
done

case "$INSTALL_MODE" in
    auto) is_wsl && INSTALL_MODE="wsl" || INSTALL_MODE="desktop" ;;
    normal|dual-boot) INSTALL_MODE="desktop" ;;
    desktop|wsl) ;;
    *) fail "Unsupported package mode: $INSTALL_MODE" ;;
esac

reexec_as_target_user_if_root "$0" --mode "$INSTALL_MODE"
require_normal_user
require_arch

read_package_file() {
    local source_file="$1"
    local destination_name="$2"
    local -n destination="$destination_name"
    local raw=""
    local package_name=""
    local -A seen=()

    [[ -f "$source_file" ]] || fail "Package inventory is missing: $source_file"
    destination=()
    while IFS= read -r raw || [[ -n "$raw" ]]; do
        raw="${raw%%#*}"
        package_name="${raw#"${raw%%[![:space:]]*}"}"
        package_name="${package_name%"${package_name##*[![:space:]]}"}"
        [[ -n "$package_name" ]] || continue
        [[ "$package_name" =~ ^[a-zA-Z0-9@._+-]+$ ]] ||
            fail "Invalid package name in $source_file: $package_name"
        [[ -z "${seen[$package_name]:-}" ]] ||
            fail "Duplicate package in $source_file: $package_name"
        seen["$package_name"]=1
        destination+=("$package_name")
    done <"$source_file"

    ((${#destination[@]} > 0)) || fail "Package inventory is empty: $source_file"
}

install_official_packages() {
    local source_file="$1"
    local -a packages=()
    local package_name=""
    local -a missing=()

    read_package_file "$source_file" packages
    log "Installing ${#packages[@]} official packages for $INSTALL_MODE mode. also we are in third file and install_official_packages function."
    if [[ "$INSTALL_MODE" == "desktop" ]]; then
        # The permanent policy ignores GNOME packages to protect the installed
        # desktop. The bootstrap config uses the same dated repositories without
        # those ignores, so required GNOME dependencies can be installed. The
        # normal transaction hook still verifies the permanent policy.
        run_root pacman --config "$REPO_ROOT/configs/pacman/pacman-bootstrap.conf" \
            -S --needed --noconfirm "${packages[@]}"
    else
        run_root pacman -S --needed --noconfirm "${packages[@]}"
    fi

    for package_name in "${packages[@]}"; do
        pacman -Q "$package_name" >/dev/null 2>&1 || missing+=("$package_name")
    done
    ((${#missing[@]} == 0)) ||
        fail "Official package verification failed: ${missing[*]}"
}

install_aur_packages() {
    local source_file="$REPO_ROOT/packages/rice-aur-core.txt"
    local -a packages=()
    local package_name=""
    local failures=0

    read_package_file "$source_file" packages
    log "Installing ${#packages[@]} AUR packages as $TARGET_USER."
    if ! ensure_yay; then
        warn "yay bootstrap failed; skipping the optional AUR inventory without affecting official packages."
        return 0
    fi

    for package_name in "${packages[@]}"; do
        if ! STRICT_AUR=1 install_aur_package "$package_name"; then
            warn "AUR package failed: $package_name"
            failures=$((failures + 1))
        fi
    done
    ((failures == 0)) || warn "$failures AUR package(s) could not be installed."
}

mkdir -p -- "$TARGET_HOME/nano-backups"

if [[ "$INSTALL_MODE" == "desktop" ]]; then
    log "ib: Reeached the line for 02 script to run with verification"
    bash "$SCRIPT_DIR/02-pin-gnome-x11.sh" --verify-only
    cat "$REPO_ROOT/configs/pacman/pacman.conf" | sudo tee /etc/pacman.conf
    log "ib: Replaced the pacman configuration with my own configuration so no one messes with anything now."
    install_official_packages "$REPO_ROOT/packages/rice-pacman-core.txt"
    install_aur_packages
else
    is_wsl || fail "WSL package mode was requested outside WSL."
    install_official_packages "$REPO_ROOT/packages/wsl-pacman.txt"
fi

log "Package installation complete ($INSTALL_MODE mode)."
