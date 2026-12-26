"""Check a standalone build using only Python's standard library."""
import json
from pathlib import Path
from xml.etree import ElementTree
from zipfile import ZipFile

root = Path(__file__).resolve().parents[1]
manifest = json.loads((root / "package.json").read_bytes())
lock = json.loads((root / "package-lock.json").read_bytes())
version = manifest["version"]
assert lock["version"] == lock["packages"][""]["version"] == version

files = ["extension.js", "hover.py", "controls.json", "controls.ttf", "package.json"]
files += [f"xfwm4/{action}-{state}.png"
          for action in ("hide", "maximize", "maximize-toggled", "close")
          for state in ("prelight", "pressed")]
with ZipFile(root / (manifest["name"] + ".vsix")) as package:
    assert package.testzip() is None
    identity = ElementTree.fromstring(package.read("extension.vsixmanifest")).find(".//{*}Identity")
    for key in ("Version", "Publisher", "Id"):
        assert identity.get(key) == manifest["name" if key == "Id" else key.lower()], key
    for file in files:
        assert package.read("extension/" + file) == (root / file).read_bytes(), file
    expected = {"extension/" + file for file in files}
    expected.update({"extension/LICENSE.txt", "extension/readme.md",
                     "extension.vsixmanifest", "[Content_Types].xml"})
    assert set(package.namelist()) == expected, set(package.namelist()) ^ expected
print(f"Verified {manifest['name']} {version} and all packaged runtime files.")
