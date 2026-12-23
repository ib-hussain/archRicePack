#!/usr/bin/env bash
# Build and install the pinned Arch Rice Bootloader on an x86-64 UEFI system.

set -Eeuo pipefail
IFS=$'\n\t'
umask 022

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"

readonly BOOTLOADER_REPO="${RICE_BOOTLOADER_REPO:-https://github.com/ib-hussain/arch-bootloader.git}"
readonly BOOTLOADER_COMMIT="6114b5a18dec7c033fb05a9b4ecde6eaab910d59"
readonly PACKAGE_NAME="arch-rice-bootloader"
readonly CONFIG_SOURCE="$REPO_ROOT/configs/bootloader/ploader.conf"
readonly TARGET_USER="${RICE_TARGET_USER:-${SUDO_USER:-ibrahim}}"

BUILD_ROOT=""
ESP=""

log() { printf 'install-arch-bootloader: %s\n' "$*"; }
fail() { printf 'install-arch-bootloader: %s\n' "$*" >&2; exit 1; }

cleanup() {
    [[ -n "$BUILD_ROOT" ]] || return 0
    case "$BUILD_ROOT" in
        /var/tmp/arch-rice-bootloader.*) rm -rf -- "$BUILD_ROOT" ;;
        *) printf 'install-arch-bootloader: refusing to remove unexpected path: %s\n' \
               "$BUILD_ROOT" >&2 ;;
    esac
}
trap cleanup EXIT

run_as_builder() {
    runuser -u "$TARGET_USER" -- env \
        HOME="$TARGET_HOME" USER="$TARGET_USER" LOGNAME="$TARGET_USER" "$@"
}

secure_boot_enabled() {
    local variable="" state=""
    for variable in /sys/firmware/efi/efivars/SecureBoot-*; do
        [[ -e "$variable" ]] || continue
        state="$(od -An -t u1 -j 4 -N 1 "$variable" 2>/dev/null | tr -d '[:space:]')"
        [[ "$state" == "1" ]]
        return
    done
    return 1
}

find_esp_mount() {
    local candidate="" filesystem=""
    if [[ -n "${RICE_ESP_MOUNT:-}" ]]; then
        candidate="$RICE_ESP_MOUNT"
        [[ "$candidate" == /* && -d "$candidate" ]] ||
            fail "RICE_ESP_MOUNT must name an existing absolute directory"
        filesystem="$(findmnt -n -o FSTYPE -T "$candidate" 2>/dev/null || true)"
        [[ "$filesystem" == "vfat" ]] ||
            fail "RICE_ESP_MOUNT is not on a mounted FAT EFI filesystem: $candidate"
        printf '%s\n' "$candidate"
        return 0
    fi

    for candidate in /boot /boot/efi /efi; do
        [[ -d "$candidate" ]] || continue
        filesystem="$(findmnt -n -o FSTYPE -T "$candidate" 2>/dev/null || true)"
        if [[ "$filesystem" == "vfat" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

build_and_install_package() {
    local source_dir="" actual_commit=""
    local -a package_files=()

    log "Installing build dependencies from the configured Arch repositories."
    pacman -S --needed --noconfirm base-devel git gnu-efi

    BUILD_ROOT="$(mktemp -d /var/tmp/arch-rice-bootloader.XXXXXX)"
    chown "$TARGET_USER:$(id -gn "$TARGET_USER")" "$BUILD_ROOT"
    source_dir="$BUILD_ROOT/source"

    log "Fetching pinned bootloader commit $BOOTLOADER_COMMIT."
    run_as_builder git init -q "$source_dir"
    run_as_builder git -C "$source_dir" remote add origin "$BOOTLOADER_REPO"
    run_as_builder git -C "$source_dir" fetch --depth 1 origin "$BOOTLOADER_COMMIT"
    run_as_builder git -C "$source_dir" -c advice.detachedHead=false \
        checkout --detach FETCH_HEAD
    actual_commit="$(run_as_builder git -C "$source_dir" rev-parse HEAD)"
    [[ "$actual_commit" == "$BOOTLOADER_COMMIT" ]] ||
        fail "fetched commit does not match the pinned revision"

    log "Building $PACKAGE_NAME as $TARGET_USER."
    run_as_builder env \
        ARCH_RICE_BOOTLOADER_COMMIT="$BOOTLOADER_COMMIT" \
        ARCH_RICE_BOOTLOADER_SOURCE="$BOOTLOADER_REPO" \
        MAKEFLAGS="-j$(nproc)" \
        bash -c 'cd -- "$1" && makepkg --cleanbuild --force --noconfirm' \
        arch-rice-makepkg "$source_dir"

    mapfile -d '' package_files < <(
        find "$source_dir" -maxdepth 1 -type f \
            -name "$PACKAGE_NAME-*.pkg.tar.*" ! -name '*.sig' -print0
    )
    ((${#package_files[@]} == 1)) ||
        fail "expected one built package, found ${#package_files[@]}"

    pacman -U --noconfirm "${package_files[0]}"
}

ensure_package() {
    local commit_file="/usr/share/$PACKAGE_NAME/SOURCE_COMMIT"
    local installed_commit=""

    if [[ -r "$commit_file" ]]; then
        installed_commit="$(tr -d '[:space:]' <"$commit_file")"
    fi
    if [[ "$installed_commit" == "$BOOTLOADER_COMMIT" ]] &&
            command -v ploader-install >/dev/null 2>&1; then
        log "Pinned bootloader package is already installed."
        return 0
    fi

    build_and_install_package
    [[ -r "$commit_file" ]] || fail "installed package has no source-commit record"
    installed_commit="$(tr -d '[:space:]' <"$commit_file")"
    [[ "$installed_commit" == "$BOOTLOADER_COMMIT" ]] ||
        fail "installed package does not match the pinned commit"
}

ensure_grub_fallback() {
    local grub_binary="$ESP/EFI/ArchLinux/grubx64.efi"
    local firmware_entries=""
    local install_required=0

    firmware_entries="$(efibootmgr 2>/dev/null || true)"
    [[ -f "$grub_binary" ]] || install_required=1
    grep -Eq '^Boot[[:xdigit:]]{4}\*?[[:space:]]+ArchLinux([[:space:]]|$)' \
        <<<"$firmware_entries" || install_required=1

    if ((install_required)); then
        log "Installing GRUB as the Arch chainloader and firmware fallback."
        grub-install --target=x86_64-efi --efi-directory="$ESP" \
            --bootloader-id=ArchLinux
    fi
    [[ -f "$grub_binary" ]] || fail "GRUB EFI fallback was not created: $grub_binary"

    if [[ ! -s /boot/grub/grub.cfg ]]; then
        log "Generating the missing GRUB configuration."
        grub-mkconfig -o /boot/grub/grub.cfg
    fi
}

configure_grub_backend() {
    local defaults="${1:-/etc/default/grub}"
    local config="${2:-/boot/grub/grub.cfg}"
    local new_defaults="" new_config="" saved_defaults=""
    [[ -f "$defaults" ]] || fail "GRUB defaults file is missing: $defaults"
    log "Configuring GRUB as the hidden one-second backend (Esc for recovery)."

    # Arch's grub-mkconfig need not read distro-specific grub.d drop-ins.
    # Set the backend policy in the actual defaults file; preserve existing
    # kernel parameters, saved Linux entries and disk configuration. Ploader
    # discovers other OSes itself, so os-prober must not force a second menu.
    saved_defaults="$(mktemp "$(dirname -- "$defaults")/.grub-arch-rice-backup.XXXXXX")"
    new_defaults="$(mktemp "$(dirname -- "$defaults")/.grub-arch-rice.XXXXXX")"
    new_config="$(mktemp "$(dirname -- "$config")/.grub-arch-rice.XXXXXX")"
    cp -a -- "$defaults" "$saved_defaults"
    if [[ ! -e "$defaults.pre-arch-rice-backend" ]]; then
        cp -a -- "$defaults" "$defaults.pre-arch-rice-backend"
    fi
    if [[ -s "$config" && ! -e "$config.pre-arch-rice-backend" ]]; then
        cp -a -- "$config" "$config.pre-arch-rice-backend"
    fi
    if ! sed -E '/^[[:space:]]*(export[[:space:]]+)?GRUB_(TIMEOUT(_STYLE)?|HIDDEN_TIMEOUT(_QUIET)?|DISABLE_OS_PROBER)[[:space:]]*=/d; /^# Arch Rice Bootloader backend timeout policy\.$/d' \
        "$defaults" >"$new_defaults"; then
        rm -f -- "$saved_defaults" "$new_defaults" "$new_config"
        fail "could not stage GRUB defaults"
    fi
    printf '%s\n' '# Arch Rice Bootloader backend timeout policy.' \
        'GRUB_TIMEOUT_STYLE=hidden' 'GRUB_TIMEOUT=1' 'GRUB_DISABLE_OS_PROBER=true' >>"$new_defaults"
    chmod --reference="$defaults" "$new_defaults"
    chown --reference="$defaults" "$new_defaults"
    mv -f -- "$new_defaults" "$defaults"

    # Generate and syntax-check a separate file. Never overwrite a working
    # GRUB configuration with a failed or incomplete generation.
    if grub-mkconfig -o "$new_config" &&
            grub-script-check "$new_config" &&
            grep -Eq '^[[:space:]]*set[[:space:]]+timeout_style=hidden([[:space:]]|$)' "$new_config" &&
            grep -Eq '^[[:space:]]*set[[:space:]]+timeout=1([[:space:]]|$)' "$new_config" &&
            mv -f -- "$new_config" "$config"; then
        rm -f -- "$saved_defaults"
    else
        mv -f -- "$saved_defaults" "$defaults"
        rm -f -- "$new_defaults" "$new_config" "$new_config.new"
        fail "GRUB backend generation/validation failed; previous defaults and boot menu preserved"
    fi
}

place_bootloader_first() {
    local line="" loader_id="" boot_order="" new_order="" id=""
    local firmware_entries=""
    local -a ordered_ids=()

    firmware_entries="$(efibootmgr)"
    while IFS= read -r line; do
        if [[ "$line" == "BootOrder: "* ]]; then
            boot_order="${line#BootOrder: }"
        fi
        if [[ "$line" =~ ^Boot([[:xdigit:]]{4})\*?[[:space:]]+Arch[[:space:]]Rice[[:space:]]Bootloader([[:space:]].*)?$ ]]; then
            loader_id="${BASH_REMATCH[1]^^}"
        fi
    done <<<"$firmware_entries"

    [[ -n "$loader_id" ]] || fail "firmware entry 'Arch Rice Bootloader' was not created"
    [[ -n "$boot_order" ]] || fail "firmware did not report a BootOrder"

    IFS=',' read -r -a ordered_ids <<<"$boot_order"
    new_order="$loader_id"
    for id in "${ordered_ids[@]}"; do
        id="${id//[[:space:]]/}"
        id="${id^^}"
        [[ "$id" =~ ^[0-9A-F]{4}$ && "$id" != "$loader_id" ]] || continue
        new_order+=",$id"
    done
    if [[ "$new_order" != "${boot_order^^}" ]]; then
        log "Placing Arch Rice Bootloader first in UEFI BootOrder."
        efibootmgr -o "$new_order"
    fi
}

main() {
    local installed_commit=""

    [[ "$EUID" -eq 0 ]] || fail "run this script as root"
    [[ "$(uname -m)" == "x86_64" ]] || fail "only x86-64 UEFI systems are supported"
    [[ -d /sys/firmware/efi/efivars ]] ||
        fail "EFI variables are unavailable; boot the system in UEFI mode"
    [[ -f "$CONFIG_SOURCE" ]] || fail "managed Ploader configuration is missing"
    id "$TARGET_USER" >/dev/null 2>&1 || fail "target user does not exist: $TARGET_USER"
    TARGET_HOME="$(getent passwd "$TARGET_USER" | awk -F: 'NR == 1 {print $6}')"
    [[ -n "$TARGET_HOME" && "$TARGET_HOME" == /* ]] ||
        fail "could not determine the home directory for $TARGET_USER"
    readonly TARGET_HOME

    secure_boot_enabled &&
        fail "Secure Boot is enabled; this unsigned EFI build cannot be installed safely"
    ESP="$(find_esp_mount)" ||
        fail "could not find a mounted FAT ESP at /boot, /boot/efi, or /efi; set RICE_ESP_MOUNT"
    log "Using EFI System Partition mounted at $ESP."

    pacman -S --needed --noconfirm dosfstools efibootmgr grub
    ensure_package
    ensure_grub_fallback
    configure_grub_backend

    log "Installing the graphical UEFI boot manager."
    ploader-install --yes
    [[ -f "$ESP/EFI/ploader/ploader_x64.efi" ]] ||
        fail "Ploader EFI binary was not installed on the selected ESP"
    install -Dm644 "$CONFIG_SOURCE" "$ESP/EFI/ploader/ploader.conf"

    [[ -f "$ESP/EFI/ploader/theme/bg/background.jpg" ]] ||
        fail "Ploader background is missing after installation"
    [[ -f "$ESP/EFI/ploader/theme/font.png" ]] ||
        fail "Ploader font atlas is missing after installation"
    place_bootloader_first

    installed_commit="$(tr -d '[:space:]' \
        <"/usr/share/$PACKAGE_NAME/SOURCE_COMMIT")"
    log "Installed $PACKAGE_NAME commit $installed_commit."
    log "UEFI now starts Arch Rice Bootloader; its Arch entry chainloads GRUB."
}

main "$@"
