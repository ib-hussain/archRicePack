#!/usr/bin/env bash
# Run against a sibling arch-bootloader checkout after make. No firmware writes.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
boot=${1:-../arch-bootloader}
cp "$boot/ploader/ploader_x64.efi" "$tmp/input.efi"
sed -e "s@^keys=.*@keys=$tmp/keys@" -e "s@^image=.*@image=$tmp/input.efi@" \
    -e "s/== 0:/== $(id -u):/g" installation/sign-ploader.sh >"$tmp/sign"
bash "$tmp/sign" "$tmp/first.efi" 2>"$tmp/log" || { tail -3 "$tmp/log"; exit 1; }
cp "$tmp/keys/db.pem" "$tmp/first.pem"
bash "$tmp/sign" "$tmp/second.efi"
sbverify --cert "$tmp/first.pem" "$tmp/second.efi"
if sbverify --cert "$tmp/first.pem" "$boot/release/1/ploader_x64.efi" >/dev/null 2>&1; then exit 1; fi
printf 'X' | dd of="$tmp/second.efi" bs=1 seek=4096 conv=notrunc status=none
if sbverify --cert "$tmp/first.pem" "$tmp/second.efi" >/dev/null 2>&1; then exit 1; fi
chmod 644 "$tmp/keys/db.key"
if bash "$tmp/sign" "$tmp/third.efi" 2>/dev/null; then exit 1; fi
echo 'PASS: signing, key reuse, unrelated certificate, tampering and unsafe permissions'
