#!/usr/bin/env bash
# Install bootloader artwork, the account picture, and the wallpaper service.

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=00-common.sh
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_x11_session
require_arch

readonly WALLPAPER_SOURCE="$REPO_ROOT/assets/wallpapers"
readonly WALLPAPER_DEST="$TARGET_HOME/.local/share/backgrounds/rice/wallpapers"
readonly ROTATOR_SOURCE="$REPO_ROOT/home-dir/.local/bin/rice-wallpaper-rotator"
readonly ROTATOR_DEST="$TARGET_HOME/.local/bin/rice-wallpaper-rotator"
readonly SERVICE_SOURCE="$REPO_ROOT/home-dir/.config/systemd/user/rice-wallpaper-rotator.service"
readonly SERVICE_DEST="$TARGET_HOME/.config/systemd/user/rice-wallpaper-rotator.service"

install_grub_artwork() {
    local generated_config=""
    local -a grub_settings=(
        '# Managed by archRicePack.'
        'GRUB_BACKGROUND="/boot/grub/bg.png"'
        'GRUB_DEFAULT=saved'
        'GRUB_SAVEDEFAULT=true'
        'GRUB_COLOR_NORMAL="light-blue/black"'
        'GRUB_COLOR_HIGHLIGHT="light-cyan/blue"'
        'GRUB_INIT_TUNE="480 440 1"'
    )
    if [[ ! -f "$REPO_ROOT/assets/bg.png" ]]; then
        warn "GRUB artwork is missing: assets/bg.png"
        return 0
    fi
    if [[ ! -f /etc/default/grub ]]; then
        warn "/etc/default/grub is absent; skipping GRUB artwork."
        return 0
    fi

    log "Installing the GRUB background through an idempotent configuration drop-in."
    run_root install -Dm644 "$REPO_ROOT/assets/bg.png" /boot/grub/bg.png
    run_root install -d -m755 /etc/default/grub.d
    if [[ -d /sys/firmware/efi ]]; then
        grub_settings+=(
            'GRUB_TIMEOUT_STYLE=hidden'
            'GRUB_TIMEOUT=1'
            'GRUB_DISABLE_OS_PROBER=true'
        )
    else
        grub_settings+=(
            'GRUB_TIMEOUT_STYLE=menu'
            'GRUB_TIMEOUT=3'
            'GRUB_DISABLE_OS_PROBER=false'
        )
    fi
    printf '%s\n' "${grub_settings[@]}" |
        run_root tee /etc/default/grub.d/99-arch-rice-pack.cfg >/dev/null

    if command -v grub-mkconfig >/dev/null 2>&1; then
        generated_config="$(make_temp_file)"
        register_temp_path "$generated_config"
        if run_root grub-mkconfig -o "$generated_config"; then
            run_root install -m600 "$generated_config" /boot/grub/grub.cfg
        else
            warn "GRUB regeneration failed; the existing boot menu was preserved."
        fi
    else
        warn "grub-mkconfig is unavailable; the background is installed but the menu was not regenerated."
    fi
}

install_arch_rice_bootloader() {
    if [[ ! -d /sys/firmware/efi ]]; then
        log "Legacy BIOS detected; GRUB remains the primary bootloader."
        return 0
    fi
    [[ -d /sys/firmware/efi/efivars ]] ||
        fail "UEFI detected, but EFI variables are unavailable. Mount efivarfs and retry."

    [[ -x "$REPO_ROOT/installation/install-arch-bootloader.sh" ]] ||
        fail "Arch Rice Bootloader installer is missing or not executable."
    log "Installing the pinned Arch Rice graphical UEFI bootloader."
    run_root env RICE_TARGET_USER="$TARGET_USER" \
        bash "$REPO_ROOT/installation/install-arch-bootloader.sh"
}

install_account_picture() {
    if [[ ! -f "$REPO_ROOT/assets/ib.png" ]]; then
        warn "Account picture is missing: assets/ib.png"
        return 0
    fi

    log "Installing the user account picture for GNOME/GDM."
    install -Dm644 "$REPO_ROOT/assets/ib.png" "$TARGET_HOME/.face"
    run_root install -Dm644 "$REPO_ROOT/assets/ib.png" \
        "/var/lib/AccountsService/icons/$TARGET_USER.png"

    # Older versions wrote a GDM 'logo' key and called it a background. That
    # key is only a logo, so remove the obsolete managed fragment.
    if [[ -f /etc/dconf/db/gdm.d/90-rice-login-background ]]; then
        run_root rm -f -- /etc/dconf/db/gdm.d/90-rice-login-background
        if command -v dconf >/dev/null 2>&1; then
            run_root dconf update || warn "Could not rebuild the GDM dconf database."
        fi
    fi
}

install_wallpapers() {
    [[ -d "$WALLPAPER_SOURCE" ]] || fail "Wallpaper source is missing: $WALLPAPER_SOURCE"
    require_command rsync

    local image_count=""
    image_count="$(find "$WALLPAPER_SOURCE" -maxdepth 1 -type f \
        \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) \
        -printf '.' | wc -c)"
    ((image_count > 0)) || fail "No supported images exist in $WALLPAPER_SOURCE"

    log "Mirroring $image_count repository wallpapers into the user profile."
    mkdir -p -- "$WALLPAPER_DEST"
    rsync -a --delete --include='*/' \
        --include='*.png' --include='*.PNG' \
        --include='*.jpg' --include='*.JPG' \
        --include='*.jpeg' --include='*.JPEG' \
        --include='*.webp' --include='*.WEBP' \
        --exclude='*' "$WALLPAPER_SOURCE/" "$WALLPAPER_DEST/"
}

install_rotator() {
    [[ -f "$ROTATOR_SOURCE" ]] || fail "Wallpaper rotator source is missing."
    [[ -f "$SERVICE_SOURCE" ]] || fail "Wallpaper service source is missing."

    install -Dm755 "$ROTATOR_SOURCE" "$ROTATOR_DEST"
    install -Dm644 "$SERVICE_SOURCE" "$SERVICE_DEST"
    rm -f -- "$TARGET_HOME/.config/autostart/ib-wallpaper-rotator.desktop"
    rm -f -- "$TARGET_HOME/.config/autostart/rice-wallpaper-rotator.desktop"

    systemctl --user daemon-reload || warn "Could not reload the user service manager."
    systemctl --user enable --now rice-wallpaper-rotator.service ||
        warn "Wallpaper rotation could not start now; its enabled-unit link remains in home-dir."
}

apply_initial_wallpaper() {
    local first_image="" uri=""
    first_image="$(find "$WALLPAPER_DEST" -maxdepth 1 -type f \
        \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) \
        -print -quit)"
    [[ -n "$first_image" ]] || fail "Wallpaper mirror completed without any images."

    uri="$(python -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' "$first_image")"
    gs_set org.gnome.desktop.background picture-options "'scaled'"
    gs_set org.gnome.desktop.background primary-color "'#000000'"
    gs_set org.gnome.desktop.background secondary-color "'#000000'"
    gs_set org.gnome.desktop.background color-shading-type "'solid'"
    gs_set org.gnome.desktop.background picture-uri "'$uri'"
    gs_set org.gnome.desktop.background picture-uri-dark "'$uri'"
    gs_set org.gnome.desktop.screensaver picture-options "'scaled'"
    gs_set org.gnome.desktop.screensaver picture-uri "'$uri'"
}

main() {
    install_grub_artwork
    install_arch_rice_bootloader
    install_account_picture
    install_wallpapers
    install_rotator
    apply_initial_wallpaper
    log "Bootloader, account picture, and wallpaper assets are installed."
}

main "$@"
