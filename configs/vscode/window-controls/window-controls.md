# MacTahoe window controls

Stage 07 sets `org.gnome.desktop.wm.preferences button-layout` to
`:minimize,maximize,close`. This puts the three actions on the right for windows
that follow GNOME's layout. The app or toolkit still chooses the artwork.

## VS Code

Stage 10 installs a local product icon theme and keeps the integrated title
bar, menu, Command Centre and existing colours. The extension contains only
a manifest, an icon mapping and a colour font. It changes the minimize, maximize,
restore and close glyphs. VS Code still handles the clicks, button spacing,
hover backgrounds and inactive state. Other icons fall back to VS Code's defaults.
Only one product icon theme can be active. File icons and editor colour themes
are separate.

To try this on an existing install without restoring the full dconf snapshot or
replacing your settings, run these commands from the repository root.

```bash
gsettings set org.gnome.desktop.wm.preferences button-layout ':minimize,maximize,close'
code --install-extension "$PWD/configs/vscode/mactahoe-window-controls.vsix"
```

In **Preferences → Open User Settings (JSON)** remove the old
`window.customTitleBarVisibility` override and merge these values. Quit all
Code windows and reopen Code. Keep the blue bar and check the green button
both maximized and restored.

```json
{
  "window.titleBarStyle": "custom",
  "window.controlsStyle": "custom",
  "workbench.productIconTheme": "mactahoe-window-controls"
}
```

To undo, remove these three keys or restore their previous values and run
`code --uninstall-extension ib-hussain.mactahoe-window-controls`. Restart Code.

### Optional MacTahoe Hover 1.1 for Windows and GNOME X11

Keep the existing VSIX and the three settings above. If you see the three
circles you can skip installation. Stop any previous hover helper with
Ctrl+C first. Stage 10 does not install or start this optional program.

**Windows with the blue integrated title bar at 100%** — Double-click
`Start-Windows.cmd` in this folder. It runs the second command below.
Install PySide6 only if needed.

```powershell
python -m pip install PySide6-Essentials
python configs/vscode/window-controls/hover.py --fixed --debug
```

This mode skips screen capture and places the artwork relative to the
upper-right corner of the active Code window. It assumes the #007acc blue
bar and three 46 × 35 pixel cells. Use `--fixed 1.25` for a 125% layout.
Choose automatic detection instead if the theme, layout or scale differs.

**Automatic detection** — On Windows run the same command without
`--fixed`. On Arch, run from a GNOME X11 session.

```bash
sudo pacman -S --needed pyside6 python-xlib
/usr/bin/python configs/vscode/window-controls/hover.py --debug
```

Automatic mode checks up to 540 × 90 pixels in memory near the active
Code window's upper-right corner while the pointer is there. It looks for
three aligned discs with approximate MacTahoe colours. It saves and sends
no pixels. If it cannot identify the controls it leaves the window alone.
On blue bars it covers the rectangular hover highlight. On other colours
it draws only the circle.

**Check the result** — Keep the terminal running. Hover yellow for minus,
green for maximize and red for close. The green artwork changes when the
window is maximized. Holding the mouse button displays the pressed artwork.
In debug mode the terminal prints the matched action and position. Stop
with Ctrl+C to return to the static circles.

Code still receives the clicks. The helper uses the XFWM prelight and
pressed images without modifying the editor installation, GTK or your
profile. It does not change inactive buttons. Fixed positioning can drift
if Code changes its layout. A covered window or unusual display colours
can prevent automatic matching.

The [VS Code icon API](https://code.visualstudio.com/api/extension-guides/product-icon-theme)
defines glyphs without separate pointer states. [Electron's Linux controls](https://github.com/electron/electron/pull/52461)
use symbolic icons and their own rendering. GTK rules cannot select the
buttons drawn inside Code's custom bar.

To run the offscreen helper tests with PySide6, use
`python tests/vscode-hover.py`. Check native clicks, focus and scaling on a
desktop before enabling any automatic startup.

### Linux window settings

The table covers the desktop settings in VS Code 1.151.1. Prefix each entry
with `window.`. Use **Preferences → Open Default Settings (JSON)** to compare
your installed version.

| Setting | Values | Effect |
| --- | --- | --- |
| `titleBarStyle` | custom, native | Integrated bar or system frame |
| `controlsStyle` | custom, native, hidden | VS Code icons, Electron controls or no controls in a custom bar |
| `customTitleBarVisibility` | auto, windowed, never | Hide the custom row in fullscreen or with a native frame |
| `commandCenter` | boolean | Show the command and search box |
| `title`, `titleSeparator` | strings | Title template and separator |
| `menuStyle` | inherit, custom, native | Menus and context menus. A custom title bar restricts native menus |
| `menuBarVisibility` | classic, visible, toggle, hidden, compact | Menu location and visibility |
| `customMenuBarAltFocus`, `enableMenuBarMnemonics` | boolean | Alt focus and menu shortcuts |
| `doubleClickIconToClose` | boolean | Double-click the app icon to close |
| `dialogStyle` | native, custom | Dialog appearance |
| `density.editorTabHeight`, `density.layout` | default, compact | Tab height and workbench spacing |
| `autoDetectColorScheme`, `autoDetectHighContrast` | boolean | Switch themes with OS preferences |
| `zoomLevel`, `zoomPerWindow` | number, boolean respectively | UI zoom and whether each window keeps its own zoom |
| `newWindowDimensions` | default, inherit, offset, maximized, fullscreen | Initial size and state |
| `newWindowProfile` | profile name or null | Default profile for new windows |
| `openFilesInNewWindow`, `openFoldersInNewWindow` | on, off, default | Reuse windows or open new ones |
| `openWithoutArgumentsInNewWindow` | on, off | Behaviour when launching Code without a path |
| `restoreWindows` | preserve, all, folders, one, none | Session restoration |
| `restoreFullscreen`, `closeWhenEmpty` | boolean | Restore fullscreen or close empty windows |
| `confirmBeforeClose` | always, keyboardOnly, never | Confirm closing a window |
| `confirmSaveUntitledWorkspace` | boolean | Ask before discarding an untitled workspace |

On Linux, `window.systemColorTheme`, `window.border`, `window.nativeTabs`,
`window.nativeFullScreen` and `window.clickThroughInactive` are excluded by
platform checks in this version.

### Rebuilding the VSIX

Only maintainers need fontTools and the VS Code packaging CLI.
Run in `configs/vscode/window-controls`, bumping the extension version for
a new release. The installer uses the bundled VSIX offline.

```bash
python3 build-font.py
npx --yes @vscode/vsce@4.1.1 package --no-dependencies --skip-license --out ../mactahoe-window-controls.vsix
```

See the [product icon theme API](https://code.visualstudio.com/api/extension-guides/product-icon-theme)
and [VS Code title bar implementation](https://github.com/microsoft/vscode/blob/5333c1dd678257d8b3d71cbd683e0923ad2d3d0d/src/vs/workbench/electron-browser/parts/titlebar/titlebarPart.ts).
