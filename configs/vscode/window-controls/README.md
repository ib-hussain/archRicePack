# MacTahoe Window Controls 2.0.0

Keep VS Code’s integrated title bar, menus and Command Centre. The product icon
theme supplies yellow, green and red circles. On Windows and Linux X11, a local
Python helper displays MacTahoe images on hover and press, including a different
green symbol when the window is maximized. VS Code handles the clicks.

## Install or upgrade

Run the commands below from this folder. In archRicePack it is
`configs/vscode/window-controls/`. You can copy the whole folder to another
machine. Installing the included VSIX does not require Node.js or a build.

1. Stop any old standalone hover helper with Ctrl+C. Keep your settings if
   you already see the circles.
2. Install the hover dependencies for your platform below. Skip this step if
   the 1.1 helper or the 1.2 extension already works with your Python.
3. In VS Code, open **Extensions → … → Install from VSIX…** and select
   `mactahoe-window-controls.vsix`. Alternatively, run the following command.

```sh
code --install-extension ./mactahoe-window-controls.vsix --force
```

4. In **Preferences → Open User Settings (JSON)** merge the following keys.
   Remove an old `window.customTitleBarVisibility` override set to `never`.
   Keep your other settings.

```json
{
  "window.titleBarStyle": "custom",
  "window.controlsStyle": "custom",
  "workbench.productIconTheme": "mactahoe-window-controls"
}
```

5. Quit all VS Code windows and reopen Code. Hover each button, then maximize
   and check the green restore artwork. No terminal or batch file needs to
   stay open. The extension starts the helper in the focused Code window,
   pauses it on focus loss and releases it after 30 seconds in the background.
   Closing Code or switching product icon themes stops it.

### Windows

Use Python 3.10 or newer with a compatible PySide6 wheel. In PowerShell run

```powershell
python -m pip install -r requirements.txt
```

### Arch Linux on X11

The full archRicePack desktop installer includes the dependencies and installs
the VSIX in Stage 10. For an existing Arch installation run

```bash
sudo pacman -S --needed pyside6 python-xlib
```

### Other Linux X11 desktops

Use Python 3.10 or newer. If using a virtual environment, set
`mactahoe.pythonPath` to its absolute Python executable path in User Settings.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -c "import sys; print(sys.executable)"
```

The VSIX builds on Windows, Linux and macOS. The hover helper requires
Windows or X11. It does not replace native macOS or Wayland controls.

## Appearance and troubleshooting

| User setting | Purpose |
| --- | --- |
| `mactahoe.hoverMode` | `fixed` uses three 46 × 35 pixel cells on a #007acc blue bar without reading the screen. `automatic` locates coloured circles on other layouts. `off` keeps only the static icons. |
| `mactahoe.scale` | Fixed mode uses 1 at 100% or 1.25 at 125%. Adjust if the overlay is misaligned. |
| `mactahoe.pythonPath` | Full local path to the Python executable with PySide6 installed. The default is `python.exe` on Windows or `/usr/bin/python3` on Linux. |

Automatic mode examines up to 540 × 90 visible pixels near the active Code
window’s upper-right corner while the pointer is there. The image stays in
memory. No pixels are saved or transmitted. Mixed DPI, covered controls,
fullscreen or changes to Code’s layout may prevent a match.

- **Circles stay blank on hover.** Check **View → Output → MacTahoe Window
  Controls**. Verify the selected Python with
  `python -c "import sys, PySide6; print(sys.executable)"` and use that path
  in Settings. Run **MacTahoe: Restart Hover** from the Command Palette.
- **Wrong colours or positions.** Try `automatic` or adjust the fixed scale.
- **Manual diagnostics.** Set hover mode to `off` before running
  `Start-Windows.cmd` or `python hover.py --fixed --debug`. Stop with Ctrl+C
  and restore your preferred mode afterwards.
- **Uninstall.** Restore your old product icon theme, reset the window settings
  you changed and run `code --uninstall-extension ib-hussain.mactahoe-window-controls`.
  No edits to the VS Code installation or OS startup entries need reversing.

## Build from this folder

Use Node.js 22 or newer with npm. These commands work in PowerShell, Command
Prompt and POSIX shells. For PowerShell installations that block npm.ps1,
use `npm.cmd` in place of `npm`. The first install downloads the locked
packaging tools. No global VSCE installation is needed.

```sh
npm ci --ignore-scripts
npm run build
```

This runs the JavaScript checks and produces `mactahoe-window-controls.vsix`
in this folder. The package includes the local font, Python helper, extension
entry point and all eight images from `xfwm4/`. No parent directories are used.

### Regenerate the font from source

The normal build uses the included `controls.ttf`. To regenerate it, use a
Python virtual environment with the pinned fontTools dependency before the
npm build. Use `python3` in place of `python` where appropriate.

**Windows PowerShell or Command Prompt**

```powershell
python -m venv .venv
.venv\Scripts\python.exe -m pip install -r requirements-build.txt
.venv\Scripts\python.exe build-font.py
```

**Linux or macOS**

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-build.txt
.venv/bin/python build-font.py
```

Then run `npm ci --ignore-scripts` and `npm run build` as above.

### Verify the result

```sh
npm test
python tests/verify-package.py
python tests/vscode-hover.py
```

The package check uses only Python’s standard library. The last test needs
PySide6 on Windows or Linux and uses an offscreen display. The JavaScript
tests simulate the extension host on both platforms. For live testing,
install the newly built VSIX and check hover, press, maximize, restore,
focus changes and shutdown.

## Source and licence

`extension.js` manages the helper. `hover.py` draws the click-through images.
`build-font.py` generates the colour font from vector outlines and palette
values. `controls.json` maps its glyphs. The PNGs are the MacTahoe
Dark blue HiDPI XFWM artwork bundled with archRicePack. See `LICENSE` for
GPL-3.0 terms. The companion `window-controls.md` covers Linux settings.
