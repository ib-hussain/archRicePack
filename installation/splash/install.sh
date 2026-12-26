#!/usr/bin/env bash
# Called by install-arch-bootloader.sh on UEFI only. Keep backups off the ESP.
set -Eeuo pipefail
src="$(cd -- "$(dirname -- "$0")" && pwd)"
assets=/usr/share/arch-rice-bootloader/theme/splash
theme=/usr/share/plymouth/themes/arch-rice
hook=/etc/mkinitcpio.conf.d/90-arch-rice.conf
daemon=/etc/plymouth/plymouthd.conf
background=/boot/grub/arch-rice.png
shopt -s nullglob
images=(/boot/initramfs-linux*.img)
presets=(/etc/mkinitcpio.d/linux*.preset)
(( ${#images[@]} && ${#presets[@]} )) || {
    echo 'Arch splash requires standard mkinitcpio Linux presets and /boot/initramfs-linux*.img.' >&2
    exit 1
}
# Keep each pre-existing file independently so a failed upgrade also
# removes newly introduced theme assets without deleting unrelated files.
theme_files=("$theme"/{arch-rice.plymouth,arch-rice.script,logo.png,fill.png,track.png})
saved=("$hook" "$daemon" "$background" "${theme_files[@]}" "${images[@]}")
[[ ! -L "$theme" ]] || { echo "Refusing to replace symlink $theme" >&2; exit 1; }
for file in "${saved[@]}"; do
    [[ ! -L "$file" ]] || { echo "Refusing to replace symlink $file" >&2; exit 1; }
done
backup=$(mktemp -d /var/tmp/arch-rice-splash.XXXXXXXX)
for file in "${saved[@]}"; do
    if [[ -e "$file" ]]; then
        cp -a --parents -- "$file" "$backup/" || { rm -rf -- "$backup"; exit 1; }
    fi
done
restore() {
    local status=$? failed=0 file
    trap - EXIT
    if ((status)); then
        echo 'Splash installation failed. Restoring the saved boot files.' >&2
        for file in "${saved[@]}"; do
            if [[ -f "$backup$file" ]]; then
                if ! cmp -s -- "$backup$file" "$file"; then
                    cp -f -- "$backup$file" "$file" || failed=1
                fi
            else
                rm -f -- "$file" || failed=1
            fi
        done
    fi
    if ((failed)); then
        echo "Recovery incomplete. Do not reboot. Backups retained in $backup" >&2
    else
        rm -rf -- "$backup"
    fi
    exit "$status"
}
trap restore EXIT
trap 'exit 1' HUP INT TERM
install -d -m755 "$theme"
install -m644 "$src"/arch-rice.{plymouth,script} "$assets"/{logo,fill,track}.png "$theme/"
install -Dm644 "$src/90-arch-rice.conf" "$hook"
install -Dm644 "$assets/grub.png" "$background"
plymouth-set-default-theme arch-rice
[[ "$(plymouth-set-default-theme)" == arch-rice ]]
# Arch defaults to zero. Override an old local delay inside [Daemon].
sed -i '/^\[Daemon\]/,/^\[/s/^[[:space:]]*ShowDelay[[:space:]]*=.*/ShowDelay=0/' "$daemon"
for preset in "${presets[@]}"; do
    name=${preset##*/}
    name=${name%.preset}
    mkinitcpio -p "$name"
    image="/boot/initramfs-$name.img"
    lsinitcpio "$image" > "$backup/contents"
    for item in arch-rice.plymouth arch-rice.script logo.png track.png fill.png; do
        grep -Fq "plymouth/themes/arch-rice/$item" "$backup/contents" || {
            echo "Missing $item in $image. Check custom presets and HOOKS overrides." >&2
            exit 1
        }
    done
    for item in plymouth/script.so plymouth/label-freetype.so fonts/Plymouth.ttf fonts/Plymouth-monospace.ttf; do
        grep -Fq "$item" "$backup/contents" || {
            echo "Missing $item in $image. Check Plymouth and installed fonts." >&2
            exit 1
        }
    done
    echo "Verified Plymouth theme and renderer in $image"
done
