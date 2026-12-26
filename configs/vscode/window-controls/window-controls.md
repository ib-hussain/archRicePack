# MacTahoe window controls

See the [installation and source build guide](README.md) for version 2.0.0.

Stage 07 sets `org.gnome.desktop.wm.preferences button-layout` to
`:minimize,maximize,close`. Stage 10 installs the bundled VSIX. The
[product icon theme](https://code.visualstudio.com/api/extension-guides/product-icon-theme)
supplies static glyphs. The helper adds hover and pressed artwork for the
[custom title bar](https://github.com/microsoft/vscode/blob/5333c1dd678257d8b3d71cbd683e0923ad2d3d0d/src/vs/workbench/electron-browser/parts/titlebar/titlebarPart.ts).

## Linux window settings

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
