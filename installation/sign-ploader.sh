#!/usr/bin/env bash
# Called as root by the managed installer. Never expose signing keys to makepkg.
set -euo pipefail
umask 077
keys=/etc/arch-rice-bootloader/signing
image=/usr/share/arch-rice-bootloader/unsigned/ploader_x64.efi
out=$1
[[ -s "$image" && ! -e "$out" && ! -L "$out" ]]
if [[ ! -e "$keys" ]]; then
    install -d -m700 "$(dirname "$keys")"
    temp=$(mktemp -d "$keys.XXXXXXXX")
    trap 'rm -rf -- "$temp"' EXIT
    openssl req -new -x509 -newkey rsa:2048 -noenc -sha256 -days 3650 \
        -subj '/CN=Ibrahim Hussain (ib-hussain)/OU=Arch Rice local EFI' \
        -addext 'basicConstraints=critical,CA:FALSE' \
        -addext 'keyUsage=critical,digitalSignature' \
        -addext 'extendedKeyUsage=codeSigning' \
        -keyout "$temp/db.key" -out "$temp/db.pem"
    openssl x509 -in "$temp/db.pem" -outform DER -out "$temp/db.cer"
    mv -T "$temp" "$keys"
    trap - EXIT
fi
[[ ! -L "$keys" && ! -L "$keys/db.key" && $(stat -c %u:%a "$keys") == 0:700 &&
   $(stat -c %u:%a "$keys/db.key") == 0:600 ]] || {
    echo 'Invalid local signing directory or private key. Restore the original root-only key.' >&2
    exit 1
}
openssl x509 -in "$keys/db.pem" -outform DER | cmp - "$keys/db.cer"
openssl x509 -in "$keys/db.pem" -checkend 0 -noout -fingerprint -sha256
sbsign --key "$keys/db.key" --cert "$keys/db.pem" --output "$out" "$image"
sbverify --cert "$keys/db.pem" "$out"
