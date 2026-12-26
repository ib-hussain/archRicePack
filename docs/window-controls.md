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

## Chrome on GNOME X11

Keep both Chrome themes installed. The light/dark/device selector controls
colour mode. The Linux GTK theme switches the whole browser theme.
[Chromium's Linux theme service](https://github.com/chromium/chromium/blob/159.0.8154.112/chrome/browser/themes/theme_service_aura_linux.cc)
resolves conflicting theme preferences in favour of the installed theme.
[The frame factory](https://github.com/chromium/chromium/blob/159.0.8154.112/chrome/browser/ui/views/frame/browser_frame_view_factory_views.cc)
requests toolkit buttons only on the system-theme path. A GTK stylesheet
cannot change Chrome's own caption glyphs on the custom-theme path.

### Optional preview

The installer never starts this experiment. It uses the Linux accessibility
interface to locate the focused browser's window controls and draws three
click-through circles over them. It leaves the Chrome installation, profile
files, extensions and wallpaper alone. It skips web documents. Chrome still
owns the original buttons, hover behaviour and click targets.

Requires a composited X11 session, GTK scale 1, English Chrome controls and
accessible button bounds. Arch packages are `python-gobject`, `python-cairo`,
`gtk3`, `libwnck3` and `at-spi2-core`. From the repo root, run

```bash
python3 experiments/chrome-controls.py
```

Focus each profile and test restore, maximize, move, resize and F11. Only the
active window is covered. The preview hides while positions change, so there
can be a short delay. It leaves the original buttons visible if it cannot
identify all three. A glyph can show at the edges on some builds. Switch
back to the terminal and press Ctrl+C to end the preview. No autostart or
profile changes need reversing.

Both background images are already in `assets/wallpapers`. The dark nebula
is `theme_ntp_background.png` and the Milky Way with trees is
`theme_ntp_background (2).png`. These images alone do not reproduce the
frame, tab and toolbar styling of a Chrome theme.
