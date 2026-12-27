#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin
here=$(cd -- "$(dirname -- "$0")" && pwd)
state=/etc/arch-rice-bootloader/secure
keys=/etc/arch-rice-bootloader/signing
lib=/usr/local/lib/arch-rice-secure
esp=/boot/EFI
dest=$esp/ArchRice
picker=$esp/ploader
hook=/etc/pacman.d/hooks/99-arch-rice-secure.hook
efivars=/sys/firmware/efi/efivars
grub_hash=ba96d8453efb54ec909a5d11598b8032c5b30c6654170bd5e6438d4b01bc0ffd
grub_url=https://archive.archlinux.org/packages/g/grub/grub-2%3A2.16-1-x86_64.pkg.tar.zst
shim_hash=d08da8871399e3754fc565419c1ab9200e1f71f3e58274fd158bf4bd62dfd600
die() { echo "arch-rice-secure: $*" >&2; exit 1; }
[[ $EUID == 0 && $(uname -m) == x86_64 && -d $efivars ]] || die 'Requires a running x86_64 UEFI Arch system and root.'
[[ $(findmnt -n -o FSTYPE -M /boot) == vfat ]] || die 'Mount the EFI system partition at /boot.'
exec 9>/run/arch-rice-secure.lock
flock -n 9 || die 'Another update is running.'
tmp=$(mktemp -d /var/tmp/arch-rice-secure.XXXXXXXX)
staged=''
cleanup() {
    if [[ -n "$staged" ]]; then rm -f -- "$staged"; fi
    rm -rf -- "$tmp"
}
trap cleanup EXIT
source "$here/build.sh"
read_var() { od -An -tu1 -j4 -N1 "$efivars/$1-8be4df61-93ca-11d2-aa0d-00e098032b8c" | tr -d ' '; }
enabled=$(read_var SecureBoot)
[[ $enabled == 0 || $enabled == 1 ]] || die 'Cannot read SecureBoot.'
deploy() {
    staged=$(mktemp "$2.tmp.XXXXXXXX")
    cp "$1" "$staged"
    cmp "$1" "$staged"
    sync -f "$staged"
    mv -fT "$staged" "$2"
    staged=''
}
check_chain() {
    local f
    for f in "$picker/ploader_x64.efi" "$dest"/{shimx64,grubx64,linux}.efi; do
        sbverify --cert "$keys/db.pem" "$f"
    done
    cmp "$keys/db.cer" "$dest/owner.cer"
    openssl x509 -in "$keys/db.pem" -noout -fingerprint -sha256 -checkend 0
}
check_trust() {
    python "$here/db-check.py" "$keys/db.cer"
    [[ $(read_var SetupMode) == 0 ]] || die 'Firmware is in Setup Mode.'
}
build() {
    local modules=$tmp/grub/usr/lib/grub/x86_64-efi ukify=/usr/lib/systemd/ukify
    local -a kernels=()
    local f version
    [[ -x $ukify ]] || ukify=$(command -v ukify)
    # The desktop snapshot's GRUB 2.12 is rejected by current shim.
    # Keep its recovery installation and use the tested Arch tools in isolation.
    echo "$grub_hash  $state/grub.pkg.tar.zst" | sha256sum -c -
    mkdir "$tmp/grub"
    bsdtar -xf "$state/grub.pkg.tar.zst" -C "$tmp/grub" usr/bin/grub-mkimage usr/lib/grub/x86_64-efi
    [[ -s $modules/sbat.csv ]] || die 'A current Arch GRUB with the vendor SBAT file is required.'
    echo "$shim_hash  $state/shimx64.efi" | sha256sum -c -
    for f in /usr/lib/modules/*/pkgbase; do
        if [[ -f $f && $(<"$f") == linux-lts && -s ${f%/*}/vmlinuz ]]; then kernels+=("${f%/*}"); fi
    done
    [[ ${#kernels[@]} == 1 ]] || die 'Expected exactly one installed linux-lts kernel.'
    version=${kernels[0]##*/}
    mkdir "$tmp/signed"
    bash "$here/sign-ploader.sh" "$tmp/signed/ploader_x64.efi"
    mkinitcpio -k "$version" -g "$tmp/initrd.img"
    lsinitcpio "$tmp/initrd.img" >"$tmp/files"
    grep -Fq 'arch-rice/arch-rice.script' "$tmp/files" || die 'Missing Plymouth theme.'
    # Use early microcode built from the root filesystem by mkinitcpio.
    if pacman -Qq intel-ucode >/dev/null 2>&1 || pacman -Qq amd-ucode >/dev/null 2>&1; then
        grep -Eq 'kernel/x86/microcode/(GenuineIntel|AuthenticAMD).bin' "$tmp/files" ||
            die 'Enable the mkinitcpio microcode hook before building the UKI.'
    fi
    build_chain "${kernels[0]}/vmlinuz" "$tmp/initrd.img" "$version" "$ukify" "$modules"
    mkdir -p "$dest"
    # Reserve room for a retained image and a staged replacement before touching the ESP.
    local need
    need=$(stat -c %s "$tmp/signed/linux.efi")
    if [[ -f $dest/linux.efi ]]; then need=$((need + $(stat -c %s "$dest/linux.efi"))); fi
    (( $(df -B1 --output=avail /boot | tail -1) > need + 4194304 )) ||
        die 'Insufficient free space on the ESP for a staged UKI and recovery copy.'
    if [[ -f $dest/linux.efi ]] && sbverify --cert "$keys/db.pem" "$dest/linux.efi" >/dev/null; then
        deploy "$dest/linux.efi" "$dest/previous.efi"
    fi
    for f in linux.efi grubx64.efi shimx64.efi; do deploy "$tmp/signed/$f" "$dest/$f"; done
    deploy "$tmp/signed/ploader_x64.efi" "$picker/ploader_x64.efi"
    deploy "$keys/db.cer" "$dest/owner.cer"
    check_chain
}
case ${1:-} in
prepare)
    [[ $enabled == 0 && ! -e $state/active ]] || die 'Use refresh for an active installation.'
    [[ $(uname -r) == *-lts ]] || die 'Boot the installed Arch linux-lts entry first.'
    [[ ! -e $dest || -f $state/cmdline ]] || die 'Existing unmanaged EFI/ArchRice directory.'
    pacman -S --needed --noconfirm systemd-ukify openssl sbsigntools python curl libarchive
    install -d -m700 "$state" "$lib"
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "$grub_url" -o "$tmp/grub.pkg.tar.zst"
    echo "$grub_hash  $tmp/grub.pkg.tar.zst" | sha256sum -c -
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "$grub_url.sig" -o "$tmp/grub.pkg.tar.zst.sig"
    pacman-key --verify "$tmp/grub.pkg.tar.zst.sig" "$tmp/grub.pkg.tar.zst"
    install -m600 "$tmp/grub.pkg.tar.zst" "$state/"
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 \
        https://deb.debian.org/debian/pool/main/s/shim/shim-unsigned_16.1-2~deb13u1_amd64.deb -o "$tmp/shim.deb"
    echo "4e9a0742fef5419879ccef6b612bfffd0e92bf7047bf23a51f04106d33628f35  $tmp/shim.deb" | sha256sum -c -
    bsdtar -xOf "$tmp/shim.deb" 'data.tar.*' | bsdtar -xOf - ./usr/lib/shim/shimx64.efi >"$tmp/shim"
    echo "$shim_hash  $tmp/shim" | sha256sum -c -
    install -m600 "$tmp/shim" "$state/shimx64.efi"
    if [[ ! -s $state/cmdline ]]; then
        sed -E 's/(^|[[:space:]])(BOOT_IMAGE|initrd)=[^[:space:]]*/ /g' /proc/cmdline >"$state/cmdline"
    fi
    grep -Eq '(^| )root=' "$state/cmdline" || die 'Check the installed kernel command line.'
    bash "$here/../install-arch-bootloader.sh" --sign-local
    install -m700 "$here/secure-boot.sh" "$lib/"
    install -m600 "$here"/{db-check.py,build.sh,chain.cfg} "$here/../sign-ploader.sh" "$lib/"
    cp "$picker/ploader.conf" "$state/standard.conf"
    sed -e 's@\\EFI\\ArchLinux\\grubx64.efi@\\EFI\\ArchRice\\shimx64.efi@' \
        -e '/^dont_scan_dirs /s/$/,EFI\/ArchRice/' "$state/standard.conf" >"$state/secure.conf"
    grep -Fq '\EFI\ArchRice\shimx64.efi' "$state/secure.conf" || die 'Unexpected picker configuration.'
    flock -u 9
    "$lib/secure-boot.sh" refresh
    echo 'Prepared. Append only EFI/ArchRice/owner.cer to firmware db. Read the activation guide.'
    ;;
refresh)
    [[ -s $keys/db.key && -s $state/cmdline ]] || die 'Run prepare first. Never replace a lost signing key automatically.'
    if [[ $enabled == 1 || -e $state/active ]]; then check_trust; fi
    build
    ;;
vbox-db)
    [[ $enabled == 0 && $(read_var SetupMode) == 1 ]] ||
        die 'This action requires Secure Boot off and Setup Mode with no Platform Key.'
    [[ $(systemd-detect-virt --vm) == oracle || $(cat /sys/class/dmi/id/product_name 2>/dev/null) == VirtualBox ]] ||
        die 'This action is only for a VirtualBox guest.'
    [[ -s $state/secure.conf && -s $keys/db.pem ]] || die 'Run prepare successfully first.'
    check_chain
    openssl x509 -in "$keys/db.pem" -outform DER | cmp - "$keys/db.cer"
    if python "$here/db-check.py" "$keys/db.cer" 2>"$tmp/db-check.log"; then
        :
    else
        [[ $? == 3 ]] ||
            { cat "$tmp/db-check.log" >&2; exit 1; }
        command -v efi-updatevar >/dev/null || die 'Install efitools in Arch and retry.'
        cert-to-efi-sig-list -g "$(cat /proc/sys/kernel/random/uuid)" "$keys/db.pem" "$tmp/owner.esl"
        efi-updatevar -a -e -f "$tmp/owner.esl" db
        python "$here/db-check.py" "$keys/db.cer"
    fi
    echo 'VirtualBox db ready. Power off fully and enroll the Oracle PK from the host. Leave Secure Boot off until activation.'
    ;;
activate)
    [[ $enabled == 0 ]] || die 'Activate from a standard boot with Secure Boot off.'
    check_trust
    check_chain
    install -Dm644 "$here/99-arch-rice-secure.hook" "$hook"
    touch "$state/active"
    deploy "$state/secure.conf" "$picker/ploader.conf"
    echo 'Secure picker selected. Test with Secure Boot off first, then enable it in firmware.'
    ;;
verify)
    check_chain
    check_trust
    cmp "$state/secure.conf" "$picker/ploader.conf"
    [[ $enabled == 1 ]] || die 'Firmware Secure Boot is still off.'
    [[ -e $state/active && -f $hook ]] || die 'Secure update hook missing.'
    compgen -G "$efivars/StubInfo-*" >/dev/null || die 'No systemd-stub boot indication in this session.'
    echo 'Firmware Secure Boot active. Owner db certificate and installed EFI signatures verified.'
    ;;
restore)
    [[ $enabled == 0 && -s $state/standard.conf ]] || die 'Disable Secure Boot first and check standard.conf.'
    deploy "$state/standard.conf" "$picker/ploader.conf"
    rm -f "$state/active" "$hook"
    echo 'Standard GRUB picker restored. Owner keys retained.'
    ;;
*) die 'Expected prepare, vbox-db, refresh, activate, verify or restore.' ;;
esac
