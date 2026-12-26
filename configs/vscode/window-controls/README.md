# MacTahoe Window Controls

Select **MacTahoe Window Controls** in **Preferences → Product Icon Theme**.
Keep the integrated title bar with both `window.titleBarStyle` and
`window.controlsStyle` set to `custom`.

On Windows and GNOME X11, VS Code starts a local Python helper for the
hover and pressed images. It pauses when this Code window loses focus
and exits when the window closes. No batch file or terminal is needed.
The helper leaves VS Code's installed files and the system theme alone.

## Requirements

- Windows uses the `python.exe` on your PATH. If you already ran MacTahoe
  Hover 1.1, use that Python installation. For a new installation run
  `python -m pip install PySide6-Essentials`.
- Arch Linux X11 uses `/usr/bin/python3`. Install `pyside6` and `python-xlib`.
- Use Python 3.10 or newer. If the icons stay static, check **Output →
  MacTahoe Window Controls**. Set `mactahoe.pythonPath` to the full local
  Python executable path if necessary, then run **MacTahoe: Restart Hover**.

## Settings

- `mactahoe.hoverMode` defaults to `fixed` for a blue #007acc title bar.
  It positions the images relative to the right edge without screen capture.
  Select `automatic` for other themes. That option checks up to 540 × 90
  visible pixels near the controls in memory. Nothing is recorded or sent.
  Select `off` to stop the helper and keep static circles.
- `mactahoe.scale` sets the fixed button scale. Use 1 for 100% or 1.25 for 125%.

The helper draws click-through artwork from MacTahoe XFWM. Code handles
the original button clicks. Fullscreen, native frames, nonstandard layouts,
and mixed-DPI desktops can affect alignment. Close any standalone copy of
the old helper before using this extension.
