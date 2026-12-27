#!/usr/bin/env bash
# Build and install the pinned Arch Rice Bootloader on an x86-64 UEFI system.

set -Eeuo pipefail
IFS=$'\n\t'
umask 022

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"

readonly BOOTLOADER_REPO="${RICE_BOOTLOADER_REPO:-https://github.com/ib-hussain/arch-bootloader.git}"
readonly BOOTLOADER_COMMIT="b04b8b2fb472212469d5cca5388daa5f89f1c8ba"
readonly PACKAGE_NAME="arch-rice-bootloader"
readonly CONFIG_SOURCE="$REPO_ROOT/configs/bootloader/ploader.conf"
readonly TARGET_USER="${RICE_TARGET_USER:-${SUDO_USER:-ibrahim}}"

SIGN_DIR=""
BUILD_ROOT=""
ESP=""

log() { printf 'install-arch-bootloader: %s\n' "$*"; }
warn() { printf 'install-arch-bootloader: warning: %s\n' "$*" >&2; }
fail() { printf 'install-arch-bootloader: %s\n' "$*" >&2; exit 1; }

cleanup() {
    if [[ -n "$SIGN_DIR" ]]; then rm -rf -- "$SIGN_DIR"; fi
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
    # Keep this transaction in a subshell so its EXIT trap never replaces
    # the outer installer's build-directory cleanup handler.
    (
        local defaults="${1:-/etc/default/grub}"
        local config="${2:-/boot/grub/grub.cfg}"
        local dropin_dir="${defaults}.d"
        local override="$dropin_dir/zz-arch-rice-bootloader.cfg"
        local txn="" new_config="" new_override=""
        local defaults_changed=0 override_changed=0 had_override=0 committed=0
        local policy_regex='^[[:space:]]*(export[[:space:]]+)?GRUB_(TIMEOUT(_STYLE)?|HIDDEN_TIMEOUT(_QUIET)?|DISABLE_OS_PROBER)[[:space:]]*='

        rollback_grub_transaction() {
            local status=$?
            trap - EXIT
            if ((!committed)); then
                if ((defaults_changed)); then
                    mv -f -- "$txn/defaults.old" "$defaults" || status=2
                fi
                if ((override_changed)); then
                    if ((had_override)); then
                        mv -f -- "$txn/override.old" "$override" || status=2
                    else
                        rm -f -- "$override" || status=2
                    fi
                fi
            fi
            [[ -z "$new_config" ]] || rm -f -- "$new_config" "$new_config.new"
            [[ -z "$new_override" ]] || rm -f -- "$new_override"
            if [[ -n "$txn" ]]; then
                if ((status == 2)); then
                    warn "GRUB rollback incomplete; recovery files retained at $txn"
                else
                    rm -rf -- "$txn"
                fi
            fi
            exit "$status"
        }
        trap rollback_grub_transaction EXIT

        [[ -f "$defaults" ]] || { warn "GRUB defaults file missing: $defaults"; exit 1; }
        [[ ! -L "$defaults" && ! -L "$override" ]] ||
            { warn "Refusing to replace a symlinked GRUB policy file"; exit 1; }
        [[ ! -e "$override" || -f "$override" ]] ||
            { warn "Managed GRUB policy path is not a regular file"; exit 1; }
        log "Configuring GRUB as the hidden one-second backend (Esc for recovery)."

        txn="$(mktemp -d "$(dirname -- "$defaults")/.arch-rice-grub.XXXXXX")" || exit 1
        install -d -m755 "$dropin_dir" || exit 1
        new_override="$(mktemp "$dropin_dir/.arch-rice-grub.XXXXXX")" || exit 1
        new_config="$(mktemp "$(dirname -- "$config")/.grub-arch-rice.XXXXXX")" || exit 1
        cp -a -- "$defaults" "$txn/defaults.old" || exit 1
        if [[ -f "$override" ]]; then
            cp -a -- "$override" "$txn/override.old" || exit 1
            had_override=1
        fi
        if [[ ! -e "$defaults.pre-arch-rice-backend" ]]; then
            cp -a -- "$defaults" "$defaults.pre-arch-rice-backend" || exit 1
        fi
        if [[ -s "$config" && ! -e "$config.pre-arch-rice-backend" ]]; then
            cp -a -- "$config" "$config.pre-arch-rice-backend" || exit 1
        fi
        if ((had_override)) && [[ ! -e "$override.pre-arch-rice-backend" ]]; then
            cp -a -- "$override" "$override.pre-arch-rice-backend" || exit 1
        fi

        # Arch GRUB 2.12.r359 explicitly sources /etc/default/grub.d/*.cfg
        # AFTER /etc/default/grub. Older archRicePack installs can contain
        # 99-arch-rice-pack.cfg with menu/os-prober settings that override
        # the base file. Keep a later managed drop-in without rewriting
        # other user settings. Also set the base file for GRUB variants
        # that do not support drop-ins.
        printf '%s\n' '# Arch Rice Bootloader backend timeout policy.' \
            'GRUB_TIMEOUT_STYLE=hidden' 'GRUB_TIMEOUT=1' \
            "GRUB_HIDDEN_TIMEOUT=''" "GRUB_HIDDEN_TIMEOUT_QUIET=''" \
            'GRUB_DISABLE_OS_PROBER=true' >"$new_override" || exit 1
        sed -E "/$policy_regex/d; /^# Arch Rice Bootloader backend timeout policy\.$/d" \
            "$defaults" >"$txn/defaults.new" || exit 1
        cat "$new_override" >>"$txn/defaults.new" || exit 1
        cat "$SCRIPT_DIR/splash/grub.cfg" >>"$new_override" || exit 1
        chmod --reference="$defaults" "$txn/defaults.new" || exit 1
        chown --reference="$defaults" "$txn/defaults.new" || exit 1
        chmod 644 "$new_override" || exit 1
        mv -f -- "$txn/defaults.new" "$defaults" || exit 1
        defaults_changed=1
        mv -f -- "$new_override" "$override" || exit 1
        override_changed=1

        # Never overwrite a working GRUB menu unless generation and syntax
        # validation succeeded AND the generated policy is actually hidden.
        if ! grub-mkconfig -o "$new_config"; then
            warn "grub-mkconfig failed; preserving previous GRUB configuration"
            exit 1
        fi
        # Only remove Arch's two informational echoes in normal splash entries.
        # Leave the packaged generator and rescue entries intact.
        if ! awk -f "$SCRIPT_DIR/splash/quiet-linux.awk" "$new_config" >"$txn/quiet.cfg" ||
                ! grep -Eq '^[[:space:]]*background_image .*arch-rice[.]png' "$txn/quiet.cfg" ||
                ! grep -Eq '^[[:space:]]*set gfxpayload=keep' "$txn/quiet.cfg"; then
            warn "GRUB did not generate the expected Arch splash and graphics settings"
            exit 1
        fi
        cat "$txn/quiet.cfg" >"$new_config" || exit 1
        if ! grub-script-check "$new_config"; then
            warn "generated GRUB configuration failed syntax validation"
            exit 1
        fi
        if ! grep -Eq '^[[:space:]]*set[[:space:]]+timeout_style=hidden([[:space:]]|$)' "$new_config" ||
                ! grep -Eq '^[[:space:]]*set[[:space:]]+timeout=1([[:space:]]|$)' "$new_config"; then
            warn "generated GRUB menu did not honour the hidden policy; another configuration may override it"
            exit 1
        fi
        mv -f -- "$new_config" "$config" || exit 1
        committed=1
        log "GRUB backend configuration validated and installed."
    )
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
    local installed_commit="" image="/usr/share/$PACKAGE_NAME/ploader_x64.efi"
    local cert="/usr/share/$PACKAGE_NAME/ib-hussain.pem"
    local -a options=(--yes)
    [[ $# == 0 || ( $# == 1 && $1 == --sign-local ) ]] || fail "usage: $0 [--sign-local]"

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

    if [[ -e /etc/arch-rice-bootloader/secure/active ]]; then
        log "Keeping the active Secure Boot configuration and refreshing signed images."
        exec /usr/local/lib/arch-rice-secure/secure-boot.sh refresh
    fi
    secure_boot_enabled &&
        fail "Secure Boot is enabled; the GRUB and kernel trust chain is not configured"
    ESP="$(find_esp_mount)" ||
        fail "could not find a mounted FAT ESP at /boot, /boot/efi, or /efi; set RICE_ESP_MOUNT"
    log "Using EFI System Partition mounted at $ESP."

    command -v mkinitcpio >/dev/null && command -v lsinitcpio >/dev/null ||
        fail "Arch Rice UEFI splash requires the standard mkinitcpio initramfs setup."
    pacman -S --needed --noconfirm dosfstools efibootmgr grub plymouth ttf-dejavu openssl sbsigntools
    ensure_package
    echo "00ce6906847403c068f9a76244284700154a500763b6a38a58bf5f8457e8b576  $image" | sha256sum -c -
    sbverify --cert "$cert" "$image"
    if [[ ${1:-} == --sign-local || -e /etc/arch-rice-bootloader/signing ]]; then
        SIGN_DIR=$(mktemp -d /run/arch-rice-sign.XXXXXXXX)
        image="$SIGN_DIR/ploader_x64.efi"
        cert=/etc/arch-rice-bootloader/signing/db.pem
        bash "$SCRIPT_DIR/sign-ploader.sh" "$image"
        options+=(--signed-x64 "$image")
    fi
    ensure_grub_fallback
    log "Installing the Arch splash and rebuilding Linux initramfs images."
    bash "$SCRIPT_DIR/splash/install.sh"
    if configure_grub_backend; then
        :
    else
        local backend_status=$?
        [[ "$backend_status" == 1 ]] || fail "GRUB policy rollback failed; inspect the recovery files before rebooting"
        [[ -s /boot/grub/grub.cfg ]] && grub-script-check /boot/grub/grub.cfg ||
            fail "No valid GRUB recovery configuration remains"
        warn "Keeping the previous working GRUB menu. Continuing with Ploader installation; a second menu may still appear."
    fi

    log "Installing the graphical UEFI boot manager."
    ploader-install "${options[@]}"
    cmp -s "$image" "$ESP/EFI/ploader/ploader_x64.efi" ||
        fail "Ploader EFI executable on the ESP does not match the verified image"
    sbverify --cert "$cert" "$ESP/EFI/ploader/ploader_x64.efi"
    log "Verified Ploader on the ESP against $cert. Secure Boot trust is separate."
    install -Dm644 "$CONFIG_SOURCE" "$ESP/EFI/ploader/ploader.conf"

    cmp -s "/usr/share/$PACKAGE_NAME/theme/bg/background.jpg" "$ESP/EFI/ploader/theme/bg/background.jpg" ||
        fail "Ploader background on the ESP does not match the installed package"
    cmp -s "/usr/share/$PACKAGE_NAME/theme/font.png" "$ESP/EFI/ploader/theme/font.png" ||
        fail "Ploader font atlas on the ESP does not match the installed package"
    cmp -s "/usr/share/$PACKAGE_NAME/theme/splash/logo.png" "$ESP/EFI/ploader/theme/splash/logo.png" ||
        fail "Arch splash logo on the ESP does not match the installed package"
    place_bootloader_first

    installed_commit="$(tr -d '[:space:]' \
        <"/usr/share/$PACKAGE_NAME/SOURCE_COMMIT")"
    log "Installed $PACKAGE_NAME commit $installed_commit."
    log "UEFI now starts Arch Rice Bootloader; its Arch entry chainloads GRUB."
}

main "$@"
