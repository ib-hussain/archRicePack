#!/usr/bin/env bash
# Sourced by the root-only installer. Never sign a kernel or initrd from the ESP.
sign_image() {
    sbsign --key "$keys/db.key" --cert "$keys/db.pem" --output "$2" "$1"
    sbverify --cert "$keys/db.pem" "$2"
}

build_chain() {
    local kernel=$1 initrd=$2 version=$3 ukify=$4 modules=$5
    shift 5
    local -a initrds=()
    local file
    for file in "$@" "$initrd"; do initrds+=("--initrd=$file"); done
    "$ukify" build --linux="$kernel" "${initrds[@]}" --uname="$version" \
        --cmdline="@$state/cmdline" --os-release=@/etc/os-release --output="$tmp/linux.efi"
    "$tmp/grub/usr/bin/grub-mkimage" -d "$modules" -O x86_64-efi --sbat="$modules/sbat.csv" \
        -p /EFI/ArchRice -c "$here/chain.cfg" -o "$tmp/grubx64.efi" part_gpt fat chain boot echo halt
    sign_image "$tmp/linux.efi" "$tmp/signed/linux.efi"
    sign_image "$tmp/grubx64.efi" "$tmp/signed/grubx64.efi"
    sign_image "$state/shimx64.efi" "$tmp/signed/shimx64.efi"
}
