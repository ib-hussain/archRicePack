"""Offline checks for the installer assets and the optional X11 experiment."""
from io import BytesIO
import json
from pathlib import Path
import runpy
import unittest
from zipfile import ZipFile

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "configs/vscode"
preview = runpy.run_path(str(ROOT / "experiments/chrome-controls.py"))


class WindowControls(unittest.TestCase):
    def test_snapshot(self):
        snapshot = (ROOT / "configs/dconf/dconf-complete.ini").read_text()
        wm = snapshot.split("[org/gnome/desktop/wm/preferences]\n")[1].split("\n[")[0]
        self.assertEqual([s for s in wm.splitlines() if s.startswith("button-layout=")],
                         ["button-layout=':minimize,maximize,close'"])

    def test_packaged_icons(self):
        with ZipFile(CODE / "window-controls/mactahoe-window-controls.vsix") as package:
            for name in ("controls.json", "package.json", "controls.ttf", "hover.py", "extension.js"):
                self.assertEqual(package.read("extension/" + name),
                                 (CODE / "window-controls" / name).read_bytes())
            manifest = json.loads(package.read("extension/package.json"))
            self.assertIn("onStartupFinished", manifest["activationEvents"])
            self.assertEqual(manifest["extensionKind"], ["ui"])
            self.assertEqual(manifest["contributes"]["configuration"]["properties"]
                             ["mactahoe.hoverMode"]["default"], "fixed")
            assets = ROOT / "home-dir/.local/share/themes/MacTahoe-Dark-blue-hdpi/xfwm4"
            for action in ("hide", "maximize", "maximize-toggled", "close"):
                for state in ("prelight", "pressed"):
                    name = f"{action}-{state}.png"
                    self.assertEqual(package.read("extension/xfwm4/" + name), (assets / name).read_bytes())
            theme = json.loads(package.read("extension/controls.json"))
            font = ImageFont.truetype(BytesIO(package.read("extension/controls.ttf")), 16)
        theme_id = manifest["contributes"]["productIconThemes"][0]["id"]
        settings = (CODE / "User/settings.json").read_text()
        for key, value in (("window.titleBarStyle", "custom"), ("window.controlsStyle", "custom"),
                           ("workbench.productIconTheme", theme_id)):
            self.assertIn(f'"{key}": "{value}"', settings)
        self.assertNotIn('"window.customTitleBarVisibility": "never"', settings)
        icons = theme["iconDefinitions"]
        self.assertEqual(set(icons), {"chrome-" + k for k in ("minimize", "maximize", "restore", "close")})
        for name, icon in icons.items():
            action = name.removeprefix("chrome-").replace("restore", "maximize")
            asset = ROOT / "home-dir/.config/gtk-4.0/windows-assets" / f"titlebutton-{action}-dark.png"
            glyph = chr(int(icon["fontCharacter"][1:], 16))
            image = Image.new("RGB", (16, 16), "#007acc")
            ImageDraw.Draw(image).text((8, 8), glyph, anchor="mm", font=font, embedded_color=True)
            with Image.open(asset) as original:
                colour = original.convert("RGBA").getpixel((8, 8))[:3]
            self.assertEqual(image.getpixel((8, 8)), colour)
            self.assertEqual(image.getpixel((0, 0)), (0, 122, 204))
            index = preview["LABELS"][action]
            self.assertEqual(bytes(colour).hex(), preview["COLOURS"][index])

    def test_chrome_geometry(self):
        locate = preview["centres"]
        window = (-1280, 30, 1280, 768)
        buttons = [(0, (-110, 32, 32, 32)), (1, (-74, 32, 32, 32)), (2, (-38, 32, 32, 32))]
        self.assertEqual(locate(window, reversed(buttons)), ((-94, 48), (-58, 48), (-22, 48)))
        self.assertEqual(preview["LABELS"]["restore"], preview["LABELS"]["maximize"])
        for invalid in ([], buttons[:2], buttons + buttons[:1],
                        [(0, (-110, 62, 32, 32)), *buttons[1:]],
                        [(0, (-110, 32, 0, 0)), *buttons[1:]],
                        [(2-i, rect) for i, rect in buttons]):
            self.assertIsNone(locate(window, invalid))
        self.assertIsNone(locate((0, 0, 1280, 768), buttons))


if __name__ == "__main__":
    unittest.main()
