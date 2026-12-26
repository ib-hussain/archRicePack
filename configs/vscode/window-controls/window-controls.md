# MacTahoe window controls

Stage 07 sets `org.gnome.desktop.wm.preferences button-layout` to
`:minimize,maximize,close`. This puts the three actions on the right for windows
that follow GNOME's layout. The app or toolkit still chooses the artwork.

## VS Code

Stage 10 installs the local MacTahoe Window Controls extension and keeps
the integrated title bar, menu, Command Centre and existing colours. Its
product icon theme provides the static circles. Starting with version 1.2,
the local extension host manages the XFWM hover helper on Windows and
GNOME X11. Editor colours and file icon themes are independent.

To try this on an existing install without restoring the full dconf snapshot or
replacing your settings, run this command from the repository root.

```bash
code --install-extension ./configs/vscode/mactahoe-window-controls.vsix --force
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

### Managed hover on Windows and Arch X11

Stop the old 1.1 batch file and install the new VSIX once. Restart Code.
With the theme and settings above, the extension starts the helper locally
after startup. It pauses on focus loss, releases the process after 30
seconds in the background and starts again on refocus. Closing the window,
disabling the extension or choosing another product icon theme stops it.
Nothing is registered to run at OS login.

The extension needs Python 3.10 or later. Windows users who already ran
the 1.1 helper have the dependencies. For a new Windows installation use
`python -m pip install PySide6-Essentials`. For Arch X11 install the helper
dependencies with `sudo pacman -S --needed pyside6 python-xlib`. Without
these the static icon theme still works.

See **Output → MacTahoe Window Controls** to check startup. If VS Code
finds a different Python than your terminal, run
`python -c "import sys; print(sys.executable)"` in the working terminal.
Set **MacTahoe → Python Path** to that full path in User Settings. Use
**MacTahoe: Restart Hover** to retry after installing dependencies.

- `mactahoe.hoverMode` defaults to `fixed` for the #007acc title bar and
  three 46 × 35 button cells. This mode never reads the screen.
- `mactahoe.scale` defaults to 1. Use 1.25 for a 125% layout.
- Set `mactahoe.hoverMode` to `automatic` for other layouts. This checks
  at most 540 × 90 visible pixels near the controls in memory. Overlapping
  windows, scaling and unusual colours may prevent matching. No images
  are saved or sent.
- Set it to `off` for static circles only. If testing the standalone
  `Start-Windows.cmd` launcher manually, use this setting first.

Code receives all clicks. Check the minus, maximize, restore and close
images by hovering, then hold a button briefly to see its pressed state.
The helper does not modify Code's installation, GTK or the OS theme.

The [VS Code icon API](https://code.visualstudio.com/api/extension-guides/product-icon-theme)
defines glyphs without separate pointer states. [Electron's Linux controls](https://github.com/electron/electron/pull/52461)
use symbolic icons and their own rendering. GTK rules cannot select the
buttons drawn inside Code's custom bar.

Run `python tests/window-controls.py` to verify the package, then
`python tests/vscode-hover.py` for the offscreen Qt checks and
`node tests/vscode-lifecycle.cjs` for simulated extension host checks.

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

The packaging step copies eight XFWM PNGs from the repository. Only run
`build-font.py` with fontTools if changing the static glyphs.
Run in `configs/vscode/window-controls`, bumping the extension version for
a new release. The installer uses the bundled VSIX offline.

```bash
npx --yes @vscode/vsce@4.1.1 package --no-dependencies --skip-license --out ../mactahoe-window-controls.vsix
```

See the [product icon theme API](https://code.visualstudio.com/api/extension-guides/product-icon-theme)
and [VS Code title bar implementation](https://github.com/microsoft/vscode/blob/5333c1dd678257d8b3d71cbd683e0923ad2d3d0d/src/vs/workbench/electron-browser/parts/titlebar/titlebarPart.ts).
