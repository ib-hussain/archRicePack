#!/usr/bin/env bash
# Configure the coherent Arch snapshot that contains the last normal GNOME
# Xorg session, optionally reconciling an existing installation to it.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

readonly SNAPSHOT_DATE="2025/09/21"
readonly SNAPSHOT_ROOT="https://archive.archlinux.org/repos/$SNAPSHOT_DATE"
readonly EXPECTED_GNOME_MAJOR="48"
readonly PACMAN_SOURCE_DIR="$REPO_ROOT/configs/pacman"
readonly BOOTSTRAP_CONFIG="$PACMAN_SOURCE_DIR/pacman-bootstrap.conf"
readonly FINAL_CONFIG="$PACMAN_SOURCE_DIR/pacman.conf"
readonly VERIFY_SOURCE="$PACMAN_SOURCE_DIR/verify-x11-snapshot"
readonly HOOK_SOURCE="$PACMAN_SOURCE_DIR/00-archrice-x11-snapshot.hook"
readonly VERIFY_DEST="/usr/local/lib/archRicePack/verify-x11-snapshot"
readonly HOOK_DEST="/etc/pacman.d/hooks/00-archrice-x11-snapshot.hook"
# These packages existed in current Arch repositories after the selected
# snapshot, but have no matching package in the 2025-09-21 archive. They
# cannot coexist with the archived version of their dependency stack.
readonly -a SNAPSHOT_RETIRED_PACKAGES=(
    python-brltty
)

MODE="configure"

usage() {
    cat <<'USAGE'
Usage: 01-pin-gnome-x11.sh [--configure-only|--reconcile|--verify-only]

  --configure-only  Install the permanent snapshot policy. This fails if an
                    already-installed GNOME Shell is not version 48.
  --reconcile       Downgrade/upgrade the complete official-package system to
                    the coherent 2025/09/21 Arch snapshot, then lock it.
                    Run this from a TTY, rescue environment, or chroot.
  --verify-only     Verify the installed policy and GNOME version without
                    changing anything.

With no option, --configure-only is used.
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --configure-only)
            MODE="configure"
            shift
            ;;
        --reconcile)
            MODE="reconcile"
            shift
            ;;
        --verify-only)
            MODE="verify"
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            fail "Unknown GNOME X11 snapshot option: $1"
            ;;
    esac
done

installed_gnome_major() {
    local version=""

    pacman -Q gnome-shell >/dev/null 2>&1 || return 1
    version="$(pacman -Q gnome-shell | awk '{print $2}')"
    version="${version#*:}"
    printf '%s\n' "${version%%.*}"
}

validate_repository_config() {
    local config="$1"
    local repository=""
    local servers=""
    local server=""

    for repository in core extra multilib; do
        servers="$(pacman-conf -c "$config" -r "$repository" Server)"
        [[ -n "$servers" ]] || fail "$config has no server for $repository."
        while IFS= read -r server; do
            [[ "$server" == "$SNAPSHOT_ROOT/$repository/os/"* ]] ||
                fail "$config mixes $repository with a server outside $SNAPSHOT_DATE."
        done <<<"$servers"
    done
}

validate_permanent_guards() {
    local config="$1"
    local ignored_groups="" ignored_packages=""

    ignored_groups="$(pacman-conf -c "$config" IgnoreGroup)"
    ignored_packages="$(pacman-conf -c "$config" IgnorePkg)"
    tr ' ' '\n' <<<"$ignored_groups" | grep -Fqx gnome ||
        fail "$config does not ignore the GNOME package group."
    tr ' ' '\n' <<<"$ignored_packages" | grep -Fqx gnome-shell ||
        fail "$config does not explicitly ignore gnome-shell."
}

verify_installed_gnome() {
    local major=""

    if ! major="$(installed_gnome_major)"; then
        warn "GNOME Shell is not installed yet; version verification is deferred."
        return 0
    fi
    [[ "$major" == "$EXPECTED_GNOME_MAJOR" ]] ||
        fail "GNOME Shell $major is installed; GNOME $EXPECTED_GNOME_MAJOR is required for X11. Run --reconcile from a TTY or chroot."
    log "Verified GNOME Shell $EXPECTED_GNOME_MAJOR."
}

verify_installed_policy() {
    [[ -f /etc/pacman.conf ]] || fail "/etc/pacman.conf is missing."
    validate_repository_config /etc/pacman.conf
    validate_permanent_guards /etc/pacman.conf

    [[ -x "$VERIFY_DEST" ]] || fail "The package transaction guard is missing."
    [[ -f "$HOOK_DEST" ]] || fail "The package transaction hook is missing."
    "$VERIFY_DEST"
    verify_installed_gnome
}

install_permanent_policy() {
    backup_path /etc/pacman.conf
    [[ -e "$VERIFY_DEST" ]] && backup_path "$VERIFY_DEST"
    [[ -e "$HOOK_DEST" ]] && backup_path "$HOOK_DEST"

    run_root install -Dm644 "$FINAL_CONFIG" /etc/pacman.conf
    run_root install -Dm755 "$VERIFY_SOURCE" "$VERIFY_DEST"
    run_root install -Dm644 "$HOOK_SOURCE" "$HOOK_DEST"
    log "Installed the permanent GNOME 48/X11 package snapshot policy."
}

reconcile_system() {
    local package_name=""
    local -a installed_retirements=()

    if [[ -n "${XDG_SESSION_TYPE:-}" && "${XDG_SESSION_TYPE:-}" != "tty" ]]; then
        fail "Full snapshot reconciliation must not replace GNOME under a running graphical session. Switch to a TTY or use a chroot."
    fi
    if have_systemd && systemctl is-active --quiet gdm.service; then
        fail "GDM is running. Stop it from a TTY with: sudo systemctl isolate multi-user.target"
    fi

    # python-brltty 6.9.1 requires brltty 6.9.1, while the GNOME 48 archive
    # contains brltty 6.7 and no corresponding python-brltty package. Current
    # Orca depends on that Python binding, but archived Orca 48.6 depends on
    # brltty directly. pacman cannot solve that two-version transition itself:
    # it will not remove python-brltty while current Orca is still installed.
    #
    # Remove only this audited, unavailable package with -Rdd, then immediately
    # execute the complete archive transaction below. That brief intermediate
    # state lets pacman atomically downgrade Orca and the rest of the system to
    # their compatible archived versions. No unrelated package is removed.
    for package_name in "${SNAPSHOT_RETIRED_PACKAGES[@]}"; do
        if pacman -Q "$package_name" >/dev/null 2>&1; then
            installed_retirements+=("$package_name")
        fi
    done
    if ((${#installed_retirements[@]} > 0)); then
        log "Removing packages unavailable from the $SNAPSHOT_DATE snapshot: ${installed_retirements[*]}"
        run_root pacman -Rdd --noconfirm "${installed_retirements[@]}" ||
            fail "Could not remove an archive-incompatible package. Rerun --prepare-x11 from a TTY after resolving its reverse dependencies."
    fi

    log "Reconciling all official packages to Arch snapshot $SNAPSHOT_DATE."
    run_root env ARCH_RICE_FULL_SNAPSHOT_RECONCILE=2025-09-21 \
        pacman --config "$BOOTSTRAP_CONFIG" -Syyuu --noconfirm ||
        fail "Full snapshot reconciliation failed."
}

main() {
    require_arch
    require_command pacman
    require_command pacman-conf
    assert_repo_path "configs/pacman/pacman-bootstrap.conf"
    assert_repo_path "configs/pacman/pacman.conf"
    assert_repo_path "configs/pacman/verify-x11-snapshot"
    assert_repo_path "configs/pacman/00-archrice-x11-snapshot.hook"

    validate_repository_config "$BOOTSTRAP_CONFIG"
    validate_repository_config "$FINAL_CONFIG"
    validate_permanent_guards "$FINAL_CONFIG"

    case "$MODE" in
        reconcile)
            reconcile_system
            install_permanent_policy
            verify_installed_policy
            ;;
        configure)
            verify_installed_gnome
            install_permanent_policy
            verify_installed_policy
            ;;
        verify)
            verify_installed_policy
            ;;
    esac

    log "Arch snapshot $SNAPSHOT_DATE and GNOME $EXPECTED_GNOME_MAJOR X11 policy verified."
}

main "$@"
