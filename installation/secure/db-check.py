"""Require an exact X.509 certificate entry in the UEFI allowed database."""
import struct
import sys
import uuid
from pathlib import Path

X509 = uuid.UUID("a5c059a1-94e4-4aa7-87b5-ab155c2bf072").bytes_le

def enrolled(data, cert):
    # efivarfs prefixes the variable payload with four attribute bytes.
    pos = 4
    while pos < len(data):
        if len(data) - pos < 28:
            raise ValueError("Truncated EFI signature list")
        kind, size, header, stride = struct.unpack_from("<16sIII", data, pos)
        start, end = pos + 28 + header, pos + size
        if end > len(data) or start > end or stride <= 16 or (end - start) % stride:
            raise ValueError("Invalid EFI signature list")
        if kind == X509:
            for i in range(start, end, stride):
                if data[i + 16:i + stride] == cert:
                    return True
        pos = end
    return False

if __name__ == "__main__":
    db = Path("/sys/firmware/efi/efivars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f")
    if not db.exists() or not enrolled(db.read_bytes(), Path(sys.argv[1]).read_bytes()):
        print("Owner certificate absent from firmware db. See installation/secure-boot.md.", file=sys.stderr)
        sys.exit(3)
    print("Owner certificate found in firmware db.")
