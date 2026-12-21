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
readonly SNAPSHOT_KEYRING_VERSION="20250807.1-1"
readonly SNAPSHOT_KEYRING_URL="https://archive.archlinux.org/packages/a/archlinux-keyring/archlinux-keyring-${SNAPSHOT_KEYRING_VERSION}-any.pkg.tar.zst"
readonly SNAPSHOT_KEYRING_SHA256="94c9dfc5167213960ecf8bbffcba265fb8f0afb8ea7b71c230eaeec80989764b"
readonly PACMAN_SOURCE_DIR="$REPO_ROOT/configs/pacman"
readonly BOOTSTRAP_CONFIG="$PACMAN_SOURCE_DIR/pacman-bootstrap.conf"
readonly FINAL_CONFIG="$PACMAN_SOURCE_DIR/pacman.conf"
readonly VERIFY_SOURCE="$PACMAN_SOURCE_DIR/verify-x11-snapshot"
readonly HOOK_SOURCE="$PACMAN_SOURCE_DIR/00-archrice-x11-snapshot.hook"
readonly VERIFY_DEST="/usr/local/lib/archRicePack/verify-x11-snapshot"
readonly HOOK_DEST="/etc/pacman.d/hooks/00-archrice-x11-snapshot.hook"
FOREIGN_FILE_MANIFEST=""
# These packages existed in current Arch repositories after the selected
# snapshot, but have no matching package in the 2025-09-21 archive. They
# cannot coexist with the archived version of their dependency stack.
readonly -a SNAPSHOT_RETIRED_PACKAGES=(
    python-brltty
)
# These locally built packages are owned by archRicePack itself and must not be
# retired merely because they are absent from the official archive databases.
readonly -a SNAPSHOT_PRESERVED_LOCAL_PACKAGES=(
    arch-rice-bootloader
)

MODE="configure"

usage() {
    cat <<'USAGE'
Usage: 02-pin-gnome-x11.sh [--configure-only|--reconcile|--destructive-reconcile|--verify-only]

  --configure-only  Install the permanent snapshot policy. This fails if an
                    already-installed GNOME Shell is not version 48.
  --reconcile       Downgrade/upgrade the complete official-package system to
                    the coherent 2025/09/21 Arch snapshot, then lock it.
                    Run this from a TTY, rescue environment, or chroot.
  --destructive-reconcile
                    Delete unmanaged packages absent from the pinned snapshot
                    and the GNOME/X11 layer before rebuilding. No backups.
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
        --destructive-reconcile)
            MODE="destructive"
            export RICE_DISABLE_BACKUPS=1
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

bootstrap_snapshot_trust() {
    local keyring_temp_dir=""
    local keyring_package=""
    local keyring_backup="$BACKUP_ROOT/external/etc/pacman.d/gnupg"
    local installed_keyring=""

    require_command pacman-key
    installed_keyring="$(pacman -Q archlinux-keyring 2>/dev/null | awk '{print $2}' || true)"
    if [[ "$installed_keyring" == "$SNAPSHOT_KEYRING_VERSION" && -f /etc/pacman.d/gnupg/trustdb.gpg ]]; then
        # Refreshed packager keys can be newer than the archive keyring. Do not
        # erase them on retries: doing so makes valid signatures untrusted again.
        log "Preserving the existing snapshot keyring and refreshed keys."
    else
        keyring_temp_dir="$(make_temp_dir)"
        register_temp_path "$keyring_temp_dir"
        keyring_package="$keyring_temp_dir/archlinux-keyring-${SNAPSHOT_KEYRING_VERSION}-any.pkg.tar.zst"

        log "Downloading the pinned Arch snapshot keyring."
        download_file "$SNAPSHOT_KEYRING_URL" "$keyring_package"
        verify_sha256 "$keyring_package" "$SNAPSHOT_KEYRING_SHA256"

        # Today's keyring intentionally disables packager keys that were valid for
        # this historical snapshot. Install the keyring from the same archive date
        # using its pinned SHA-256, then rebuild pacman's trust database solely from
        # that archived official keyring. Package signature checking remains on.
        if [[ -d /etc/pacman.d/gnupg && "${RICE_DISABLE_BACKUPS:-0}" != "1" ]]; then
            run_root install -d -m700 "$(dirname -- "$keyring_backup")"
            run_root rm -rf -- "$keyring_backup"
            run_root cp -a -- /etc/pacman.d/gnupg "$keyring_backup"
            log "Backed up the current pacman keyring: $keyring_backup"
        fi

        log "Installing Arch keyring $SNAPSHOT_KEYRING_VERSION for the archive transition."
        run_root env ARCH_RICE_FULL_SNAPSHOT_RECONCILE=2025-09-21 \
            pacman --config "$BOOTSTRAP_CONFIG" -U --noconfirm "$keyring_package" ||
            fail "Could not install the pinned snapshot keyring package."

        run_root rm -rf -- /etc/pacman.d/gnupg
        run_root pacman-key --init
        run_root pacman-key --populate archlinux
    fi

    # Downloading verifies repository metadata and package signatures without
    # running package hooks against a system that may be halfway through a
    # runtime-library transition.
    log "Verifying snapshot signatures with the certificate packages."
    run_root env ARCH_RICE_FULL_SNAPSHOT_RECONCILE=2025-09-21 \
        pacman --config "$BOOTSTRAP_CONFIG" -Syyw --noconfirm \
            ca-certificates ca-certificates-utils ca-certificates-mozilla ||
        fail "The snapshot keyring could not verify signed archive packages. Refresh the relevant trusted keys before retrying."
}

remove_packages_outside_snapshot() {
    local package_name="" preserved_name="" preserve_package=0
    local -a foreign_packages=()
    local -a removable_packages=()

    # This is a recovery journal, not a backup. It survives an interrupted
    # transaction so a later run can remove files whose package records were
    # already retired successfully.
    FOREIGN_FILE_MANIFEST="$STATE_DIR/destructive-foreign-files.pending"

    # The archive databases must be current before -Qqm can identify packages
    # that have no counterpart in the pinned repository snapshot.
    run_root env ARCH_RICE_FULL_SNAPSHOT_RECONCILE=2025-09-21 \
        pacman --config "$BOOTSTRAP_CONFIG" -Syy --noconfirm
    mapfile -t foreign_packages < <(pacman --config "$BOOTSTRAP_CONFIG" -Qqm)
    for package_name in "${foreign_packages[@]}"; do
        preserve_package=0
        for preserved_name in "${SNAPSHOT_PRESERVED_LOCAL_PACKAGES[@]}"; do
            if [[ "$package_name" == "$preserved_name" ]]; then
                preserve_package=1
                log "Destructive mode: preserving repository-managed local package $package_name."
                break
            fi
        done
        ((preserve_package)) || removable_packages+=("$package_name")
    done
    foreign_packages=("${removable_packages[@]}")
    if ((${#foreign_packages[@]} > 0)); then
        for package_name in "${foreign_packages[@]}"; do
            pacman -Qql "$package_name" 2>/dev/null || true
        done | awk '/^\/?usr\// { if ($0 !~ /^\//) print "/" $0; else print }' \
            | sort -u >"$FOREIGN_FILE_MANIFEST"

        # Never delete runtime files before their archived provider is in the
        # same transaction. In current Arch, libgcc/libstdc++ are separate
        # packages; in the 2025 snapshot, gcc-libs owns those same files.
        # A physical -Rdd here removes libgcc_s.so.1 and libstdc++.so.6, which
        # immediately breaks sudo, systemd, kmod, bsdtar and initramfs hooks.
        log "Destructive mode: retiring ${#foreign_packages[@]} non-snapshot package records while preserving their files."
        run_root pacman -Rdd --dbonly --noscriptlet --noconfirm \
            "${foreign_packages[@]}" ||
            fail "Could not retire packages outside the pinned snapshot."
    fi
}

clean_retired_package_files() {
    local path=""
    local removed=0

    [[ -n "$FOREIGN_FILE_MANIFEST" && -f "$FOREIGN_FILE_MANIFEST" ]] || return 0
    while IFS= read -r path; do
        [[ "$path" == /usr/* ]] || continue
        [[ -f "$path" || -L "$path" ]] || continue
        if ! pacman -Qo -- "$path" >/dev/null 2>&1; then
            run_root rm -f -- "$path"
            removed=$((removed + 1))
        fi
    done <"$FOREIGN_FILE_MANIFEST"
    log "Destructive mode: removed $removed unowned files left by retired packages."
    run_root rm -f -- "$FOREIGN_FILE_MANIFEST"
}

install_snapshot_foundation() {
    local -a foundation=(
        base pacman glibc gcc-libs
        systemd systemd-libs
        util-linux util-linux-libs
        kmod libarchive sudo
    )

    log "Destructive mode: atomically installing the snapshot runtime foundation and reconciling official packages."
    run_root env ARCH_RICE_FULL_SNAPSHOT_RECONCILE=2025-09-21 \
        pacman --config "$BOOTSTRAP_CONFIG" -Syyuu --noconfirm \
            --overwrite '*' "${foundation[@]}" ||
        fail "Destructive snapshot rebuild failed."
}

reconcile_system() {
    local package_name=""
    local attempt=0
    local -a installed_retirements=()

    if [[ -n "${XDG_SESSION_TYPE:-}" && "${XDG_SESSION_TYPE:-}" != "tty" ]]; then
        fail "Full snapshot reconciliation must not replace GNOME under a running graphical session. Switch to a TTY or use a chroot."
    fi
    if have_systemd && systemctl is-active --quiet gdm.service; then
        fail "GDM is running. Stop it from a TTY with: sudo systemctl isolate multi-user.target"
    fi

    # An older release installed an invalid hook operation that makes every
    # pacman transaction fail, including the keyring installation below.
    if [[ -f "$HOOK_DEST" ]] && grep -Eq '^[[:space:]]*Operation[[:space:]]*=[[:space:]]*Downgrade[[:space:]]*$' "$HOOK_DEST"; then
        run_root install -Dm644 "$HOOK_SOURCE" "$HOOK_DEST"
        log "Repaired the obsolete pacman snapshot hook before reconciliation."
    fi
    bootstrap_snapshot_trust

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

    # Never overwrite package-owned firmware here: newer split packages can
    # otherwise leave duplicate ownership in pacman's database. Stop on a
    # conflict so it can be repaired with the actual package state available.
    for attempt in 1 2 3; do
        log "Reconciling official packages to $SNAPSHOT_DATE (attempt $attempt/3)."
        if run_root env ARCH_RICE_FULL_SNAPSHOT_RECONCILE=2025-09-21 \
            pacman --config "$BOOTSTRAP_CONFIG" -Syyuu --noconfirm; then
            return 0
        fi
        warn "Snapshot transaction failed; cached downloads will be reused."
    done
    fail "Full snapshot reconciliation failed after three attempts. Review the pacman errors above."
}

destructive_reconcile_system() {
    require_tty_context
    if have_systemd && systemctl is-active --quiet gdm.service; then
        fail "GDM is running. Run: sudo systemctl isolate multi-user.target"
    fi

    bootstrap_snapshot_trust
    remove_packages_outside_snapshot
    install_snapshot_foundation
    clean_retired_package_files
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
        destructive)
            destructive_reconcile_system
            install_permanent_policy
            # GNOME was intentionally removed and is installed by stage 03.
            "$VERIFY_DEST"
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
