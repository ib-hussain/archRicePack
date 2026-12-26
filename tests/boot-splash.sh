#!/usr/bin/env bash
# Exercise both initramfs implementations, the generated GRUB edits and a
# simulated linux-lts update. Run unprivileged. No host boot files are used.
set -euo pipefail
cd "$(dirname "$0")/.."
src=$PWD/installation/splash
HOOKS=(base systemd autodetect kms keyboard sd-encrypt filesystems)
source "$src/90-arch-rice.conf"
source "$src/90-arch-rice.conf"
[[ "${HOOKS[*]}" == 'base systemd plymouth autodetect kms keyboard sd-encrypt filesystems' ]]
HOOKS=(base udev keyboard encrypt plymouth filesystems)
source "$src/90-arch-rice.conf"
[[ "${HOOKS[*]}" == 'base udev plymouth keyboard encrypt filesystems' ]]
unset HOOKS
HOOKS='base udev keyboard encrypt filesystems'
source "$src/90-arch-rice.conf"
[[ "${HOOKS[*]}" == 'base udev plymouth keyboard encrypt filesystems' ]]
GRUB_CMDLINE_LINUX='cryptdevice=UUID=123:root quiet'
GRUB_CMDLINE_LINUX_DEFAULT='loglevel=3'
source "$src/grub.cfg"
source "$src/grub.cfg"
[[ "$GRUB_CMDLINE_LINUX_DEFAULT" == 'loglevel=3 splash plymouth.use-simpledrm' ]]
[[ "$GRUB_CMDLINE_LINUX" == 'cryptdevice=UUID=123:root quiet' ]]

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
awk -f "$src/quiet-linux.awk" >"$tmp/filtered" <<'CFG'
### BEGIN /etc/grub.d/10_linux ###
menuentry 'Arch' {
 echo 'Warning'
 echo 'Loading Linux ...'
 linux /vmlinuz-linux-lts quiet splash
 echo 'Loading initial ramdisk ...'
 initrd /initramfs-linux-lts.img
}
menuentry 'Rescue' {
 echo 'Rescue ...'
 linux /vmlinuz-linux-lts single
 echo 'Rescue initrd ...'
 initrd /rescue.img
}
### END /etc/grub.d/10_linux ###
### BEGIN /etc/grub.d/40_custom ###
echo 'Custom ...'
linux /custom quiet splash
### END /etc/grub.d/40_custom ###
CFG
[[ $(grep -c 'echo ' "$tmp/filtered") == 4 ]]
if command -v grub-script-check >/dev/null; then grub-script-check "$tmp/filtered"; fi

# Redirect only the installer's absolute system paths to a disposable tree.
export fixture="$tmp/system"
mkdir -p "$fixture"/{usr/share/arch-rice-bootloader/theme/splash,etc/mkinitcpio.d,boot/grub,var/tmp} "$tmp/bin"
cp "$src"/{arch-rice.*,90-arch-rice.conf} "$tmp"
sed -E "s@/(etc|usr|var|boot)/@$fixture/\\1/@g" "$src/install.sh" >"$tmp/install.sh"
for item in logo track fill grub; do
    echo "$item" >"$fixture/usr/share/arch-rice-bootloader/theme/splash/$item.png"
done
touch "$fixture/etc/mkinitcpio.d/linux-lts.preset"
echo 'good kernel' >"$fixture/boot/initramfs-linux-lts.img"
echo 'good fallback' >"$fixture/boot/initramfs-linux-lts-fallback.img"
cat >"$tmp/bin/mkinitcpio" <<'SH'
#!/bin/bash
[[ "$1 $2" == '-p linux-lts' ]] || exit 1
echo updated >"$fixture/boot/initramfs-linux-lts.img"
echo updated >"$fixture/boot/initramfs-linux-lts-fallback.img"
[[ ${FAIL_BUILD:-0} == 0 ]]
SH
cat >"$tmp/bin/lsinitcpio" <<'SH'
#!/bin/bash
printf '%s\n' usr/lib/plymouth/{script,label-freetype}.so usr/share/fonts/{Plymouth,Plymouth-monospace}.ttf usr/share/plymouth/themes/arch-rice/{arch-rice.plymouth,arch-rice.script,logo.png,track.png,fill.png}
[[ ${FAIL_LIST:-0} == 0 ]]
SH
cat >"$tmp/bin/plymouth-set-default-theme" <<'SH'
#!/bin/bash
mkdir -p "$fixture/etc/plymouth"
if [[ $# == 1 ]]; then
    printf '[Daemon]\nTheme=%s\n' "$1" >"$fixture/etc/plymouth/plymouthd.conf"
else
    echo arch-rice
fi
SH
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH"
for failure in FAIL_BUILD FAIL_LIST; do
    if env "$failure=1" bash "$tmp/install.sh"; then exit 1; fi
    grep -Fxq 'good kernel' "$fixture/boot/initramfs-linux-lts.img"
    grep -Fxq 'good fallback' "$fixture/boot/initramfs-linux-lts-fallback.img"
    [[ ! -e "$fixture/etc/plymouth/plymouthd.conf" && ! -e "$fixture/boot/grub/arch-rice.png" ]]
done
bash "$tmp/install.sh"
bash "$tmp/install.sh"
cmp "$src/arch-rice.script" "$fixture/usr/share/plymouth/themes/arch-rice/arch-rice.script"
grep -Fxq updated "$fixture/boot/initramfs-linux-lts.img"
echo 'PASS: Arch splash hooks, kernel arguments, rescue output, repeat installation and rollback'
