"""Exercise the firmware db reader without touching NVRAM."""
import runpy
import struct
from pathlib import Path

module = runpy.run_path(str(Path(__file__).resolve().parents[1] / "installation/secure/db-check.py"))
enrolled = module["enrolled"]
cert = b"test-cert"
def record(kind, data):
    return struct.pack("<16sIII", kind, 44+len(data), 0, 16+len(data)) + bytes(16) + data

other = bytes(4) + record(bytes(16), cert)
db = other + record(module["X509"], cert)
assert enrolled(db, cert)
assert not enrolled(other, cert)
assert not enrolled(db, cert[:-1])
for invalid in (db[:-1], bytes(32), other + b"X"):
    try:
        enrolled(invalid, cert)
    except ValueError:
        continue
    raise AssertionError("Invalid firmware list accepted")
print("PASS: exact owner certificate, unrelated signature types, malformed lists")
