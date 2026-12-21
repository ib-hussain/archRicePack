#!/usr/bin/env bash
# Verify the final GNOME theme, keybinding, dock, and extension state.

set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/00-common.sh"

reexec_as_target_user_if_root "$0" "$@"
require_x11_session

log "Finalising installation."

# Reconcile against the same inventories used by the installation stage. This
# prevents the finaliser from reintroducing an outdated hard-coded subset.
bash "$SCRIPT_DIR/08-setup-extensions.sh" --state-only

nautilus -q >/dev/null 2>&1 || true

bootloader_summary() {
    local candidate="" firmware_entries="" source_commit="" ploader_found=0

    echo "Bootloader:"
    if [[ ! -d /sys/firmware/efi ]]; then
        echo "  Mode=Legacy BIOS"
        echo "  Primary=GRUB"
        return 0
    fi

    echo "  Mode=UEFI"
    [[ -d /sys/firmware/efi/efivars ]] || echo "  EFIVariables=unavailable"
    if pacman -Q arch-rice-bootloader >/dev/null 2>&1; then
        echo "  Package=$(pacman -Q arch-rice-bootloader)"
    else
        echo "  Package=not installed"
    fi
    if [[ -r /usr/share/arch-rice-bootloader/SOURCE_COMMIT ]]; then
        source_commit="$(tr -d '[:space:]' \
            </usr/share/arch-rice-bootloader/SOURCE_COMMIT)"
        echo "  SourceCommit=$source_commit"
    fi
    for candidate in /boot /boot/efi /efi; do
        if [[ -f "$candidate/EFI/ploader/ploader_x64.efi" ]]; then
            echo "  ESP=$candidate"
            echo "  PloaderEFI=present"
            ploader_found=1
            [[ -f "$candidate/EFI/ArchLinux/grubx64.efi" ]] &&
                echo "  GRUBFallback=present" || echo "  GRUBFallback=missing"
            break
        fi
    done
    ((ploader_found)) || echo "  PloaderEFI=missing"
    if firmware_entries="$(run_root efibootmgr 2>/dev/null)"; then
        while IFS= read -r line; do
            case "$line" in
                "BootOrder: "*|Boot????*"Arch Rice Bootloader"*|Boot????*ArchLinux*)
                    printf '  Firmware=%s\n' "$line"
                    ;;
            esac
        done <<<"$firmware_entries"
    else
        echo "  Firmware=unavailable"
    fi
}

log "Verification summary:"
{
    echo "GTK=$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null || echo unavailable)"
    echo "Icons=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null || echo unavailable)"
    echo "Shell=$(gsettings get org.gnome.shell.extensions.user-theme name 2>/dev/null || echo unavailable)"
    echo "Buttons=$(gsettings get org.gnome.desktop.wm.preferences button-layout 2>/dev/null || echo unavailable)"
    echo "Overlay=$(gsettings get org.gnome.mutter overlay-key 2>/dev/null || echo unavailable)"
    echo "Overview=$(gsettings get org.gnome.shell.keybindings toggle-overview 2>/dev/null || echo unavailable)"
    echo "Apps=$(gsettings get org.gnome.shell.keybindings toggle-application-view 2>/dev/null || echo unavailable)"
    echo "Favourites=$(gsettings get org.gnome.shell favorite-apps 2>/dev/null || echo unavailable)"
    # echo "Power=$(powerprofilesctl get 2>/dev/null || echo unavailable)"
    echo
    bootloader_summary
    echo
    echo "MacOS dock:"
    dconf dump /org/gnome/shell/extensions/arch-style-dock/ 2>/dev/null || true
    echo
    echo "Enabled extensions:"
    gnome-extensions list --enabled 2>/dev/null || true
} | tee -a "$LOG_FILE"

log "Install finished. Log out and back in. Reboot once if icon/theme cache looks stale."
