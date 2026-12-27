#!/usr/bin/env bash
# Test the state transitions with temporary efivarfs and ESP fixtures.
set -euo pipefail
cd "$(dirname "$0")/.."
src=$PWD/installation/secure
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{vars,keys,esp/ploader,esp/ArchRice,state}
cp "$src"/{build.sh,chain.cfg,99-arch-rice-secure.hook} "$work/"
sed "s@/sys/firmware/efi/efivars@$work/vars@" "$src/db-check.py" >"$work/db-check.py"
# Redirect all writes into this fixture. Use an actual signed EFI image
# as the stand-in for each stage, with the matching public certificate.
sed -e "s@^state=.*@state=$work/state@" -e "s@^keys=.*@keys=$work/keys@" \
    -e "s@^esp=.*@esp=$work/esp@" -e "s@^hook=.*@hook=$work/test.hook@" \
    -e "s@^efivars=.*@efivars=$work/vars@" -e "s@/run/arch-rice-secure.lock@$work/lock@" \
    -e '/^export PATH=/d; /^\[\[ \$EUID/d; /findmnt -n/d' \
    "$src/secure-boot.sh" >"$work/secure-boot.sh"
release=${1:-../arch-bootloader/release/1}
cp "$release/ib-hussain.cer" "$work/keys/db.cer"
cp "$release/ib-hussain.pem" "$work/keys/db.pem"
cp "$work/keys/db.cer" "$work/esp/ArchRice/owner.cer"
for f in ploader/ploader_x64 ArchRice/linux ArchRice/shimx64 ArchRice/grubx64; do
    cp "$release/ploader_x64.efi" "$work/esp/$f.efi"
done
cd "$work"
printf 'normal\n' >state/standard.conf
printf 'secure\n' >state/secure.conf
cp state/standard.conf esp/ploader/ploader.conf
guid=8be4df61-93ca-11d2-aa0d-00e098032b8c
printf '\006\0\0\0\0' >"vars/SecureBoot-$guid"
cp "vars/SecureBoot-$guid" "vars/SetupMode-$guid"
if bash secure-boot.sh activate; then exit 1; fi
cmp state/standard.conf esp/ploader/ploader.conf
python - <<'PY'
import struct, uuid
from pathlib import Path
cert = Path("keys/db.cer").read_bytes()
header = struct.pack("<16sIII", uuid.UUID("a5c059a1-94e4-4aa7-87b5-ab155c2bf072").bytes_le,
                     44+len(cert),0,16+len(cert))
Path("vars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f").write_bytes(bytes(4)+header+bytes(16)+cert)
PY
bash secure-boot.sh activate
cmp state/secure.conf esp/ploader/ploader.conf
if bash secure-boot.sh verify; then exit 1; fi
printf '\006\0\0\0\001' >"vars/SecureBoot-$guid"
touch "vars/StubInfo-$guid"
bash secure-boot.sh verify
if bash secure-boot.sh restore; then exit 1; fi
cp "vars/SetupMode-$guid" "vars/SecureBoot-$guid"
bash secure-boot.sh restore
cmp state/standard.conf esp/ploader/ploader.conf
[[ ! -e state/active && ! -e test.hook ]]
echo 'PASS: missing trust, activation, enforcement state and restoration'
