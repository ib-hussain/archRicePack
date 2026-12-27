#!/usr/bin/env bash
# Shared fresh-install configuration for both BIOS and UEFI installations.

set -Eeuo pipefail
IFS=$'\n\t'

[[ "$EUID" -eq 0 ]] || { printf 'chroot-common: run inside arch-chroot as root\n' >&2; exit 1; }

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly BOOT_MODE="${RICE_BOOT_MODE:?RICE_BOOT_MODE must be bios or uefi}"
readonly DISK="${RICE_INSTALL_DISK:-/dev/sda}"
readonly USER_NAME="${RICE_TARGET_USER:-ibrahim}"
readonly HOST_NAME="${RICE_HOSTNAME:-ibLaptop}"
readonly TIMEZONE="${RICE_TIMEZONE:-Asia/Karachi}"
readonly LOCALE="${RICE_LOCALE:-en_US.UTF-8}"
readonly PYTHON_VERSION="${RICE_PYTHON_VERSION:-3.12.7}"
readonly SOURCE_REPO="${RICE_SOURCE_REPO:-$(cd -- "$SCRIPT_DIR/.." && pwd)}"
readonly USER_REPO="/home/$USER_NAME/archRicePack"

fail() { printf 'chroot-common: %s\n' "$*" >&2; exit 1; }
warn() { printf 'chroot-common: warning: %s\n' "$*" >&2; }

case "$BOOT_MODE" in
    bios|uefi) ;;
    *) fail "invalid boot mode: $BOOT_MODE" ;;
esac
[[ -b "$DISK" ]] || fail "install disk is not a block device: $DISK"
[[ -d "$SOURCE_REPO/.git" ]] || fail "repository checkout is missing: $SOURCE_REPO"

ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc
sed -i "s/^#${LOCALE} UTF-8/${LOCALE} UTF-8/" /etc/locale.gen
grep -Fqx "$LOCALE UTF-8" /etc/locale.gen || printf '%s UTF-8\n' "$LOCALE" >>/etc/locale.gen
locale-gen
printf 'LANG=%s\n' "$LOCALE" >/etc/locale.conf
printf 'KEYMAP=us\n' >/etc/vconsole.conf
printf '%s\n' "$HOST_NAME" >/etc/hostname
printf '127.0.0.1 localhost\n::1 localhost\n127.0.1.1 %s.localdomain %s\n' \
    "$HOST_NAME" "$HOST_NAME" >/etc/hosts

pacman -S --needed --noconfirm sudo git base-devel grub os-prober networkmanager
if [[ "$BOOT_MODE" == "uefi" ]]; then
    pacman -S --needed --noconfirm dosfstools efibootmgr gnu-efi
fi

if ! id "$USER_NAME" >/dev/null 2>&1; then
    useradd -m -G wheel,video,audio,storage,optical,input "$USER_NAME"
fi
usermod -aG wheel,video,audio,storage,optical,input "$USER_NAME"

printf 'Set the root password.\n'
passwd root
printf 'Set the password for %s.\n' "$USER_NAME"
passwd "$USER_NAME"

cat >"/etc/sudoers.d/$USER_NAME" <<EOF
$USER_NAME ALL=(ALL:ALL) NOPASSWD: ALL
EOF
chmod 0440 "/etc/sudoers.d/$USER_NAME"
visudo -cf "/etc/sudoers.d/$USER_NAME" >/dev/null || fail "invalid sudoers policy"

if [[ "$(readlink -f -- "$SOURCE_REPO")" != "$(readlink -m -- "$USER_REPO")" ]]; then
    rm -rf -- "$USER_REPO"
    cp -a -- "$SOURCE_REPO" "$USER_REPO"
fi
chown -R "$USER_NAME:$(id -gn "$USER_NAME")" "$USER_REPO"
chmod +x "$USER_REPO/install-rice.sh" "$USER_REPO/installation/"*.sh "$USER_REPO/scripts/"*.sh

# roadblock incoming
RICE_TARGET_USER="$USER_NAME" bash "$USER_REPO/install-rice.sh" \
    --chroot --target-user "$USER_NAME"
# roadblock passed

case "$BOOT_MODE" in
    bios)
        grub-install --target=i386-pc "$DISK"
        ;;
    uefi)
        [[ -d /sys/firmware/efi/efivars ]] ||
            fail "EFI variables are unavailable; boot the Arch ISO in UEFI mode"
        grub-install --target=x86_64-efi --efi-directory=/boot \
            --bootloader-id=ArchLinux
        ;;
esac

install -d -m755 /etc/default/grub.d
cat >/etc/default/grub.d/99-arch-rice-pack.cfg <<'GRUBCFG'
# Managed by archRicePack.
GRUB_DEFAULT=saved
GRUB_SAVEDEFAULT=true
GRUB_COLOR_NORMAL="light-blue/black"
GRUB_COLOR_HIGHLIGHT="light-cyan/blue"
GRUBCFG
if [[ "$BOOT_MODE" == "uefi" ]]; then
    # Ploader is the visible menu. GRUB stays hidden unless Esc is pressed,
    # and remains independently selectable from the firmware boot menu.
    printf '%s\n' \
        'GRUB_TIMEOUT_STYLE=hidden' \
        'GRUB_TIMEOUT=1' \
        'GRUB_DISABLE_OS_PROBER=true' \
        >>/etc/default/grub.d/99-arch-rice-pack.cfg
else
    printf '%s\n' \
        'GRUB_INIT_TUNE="480 440 1"' \
        'GRUB_TIMEOUT_STYLE=menu' \
        'GRUB_TIMEOUT=3' \
        'GRUB_DISABLE_OS_PROBER=false' \
        >>/etc/default/grub.d/99-arch-rice-pack.cfg
fi
if [[ "$BOOT_MODE" != "uefi" && -f "$USER_REPO/assets/bg.png" ]]; then
    install -Dm644 "$USER_REPO/assets/bg.png" /boot/grub/bg.png
    printf '%s\n' 'GRUB_BACKGROUND="/boot/grub/bg.png"' \
        >>/etc/default/grub.d/99-arch-rice-pack.cfg
fi
grub-mkconfig -o /boot/grub/grub.cfg

if [[ "$BOOT_MODE" == "uefi" ]]; then
    RICE_TARGET_USER="$USER_NAME" RICE_ESP_MOUNT=/boot \
        bash "$USER_REPO/installation/install-arch-bootloader.sh"
fi

systemctl enable NetworkManager.service gdm.service
systemctl set-default graphical.target

# Keep the historical project Python available, but do not make a long source
# build failure invalidate an otherwise bootable desktop installation.
if command -v pyenv >/dev/null 2>&1; then
    if ! runuser -u "$USER_NAME" -- env HOME="/home/$USER_NAME" \
        PYENV_ROOT="/home/$USER_NAME/.pyenv" \
        pyenv install -s "$PYTHON_VERSION"; then
        warn "pyenv could not build Python $PYTHON_VERSION; rerun it after first boot"
    else
        runuser -u "$USER_NAME" -- env HOME="/home/$USER_NAME" \
            PYENV_ROOT="/home/$USER_NAME/.pyenv" pyenv global "$PYTHON_VERSION"
    fi
fi

if [[ "$BOOT_MODE" == "uefi" ]]; then
    printf 'Chroot installation complete. Arch Rice Bootloader is primary; GRUB remains the fallback.\n'
else
    printf 'Chroot installation complete. Legacy BIOS uses GRUB.\n'
fi
printf 'First GNOME X11 login will finish user settings.\n'
