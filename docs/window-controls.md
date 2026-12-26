# MacTahoe window controls

Stage 07 sets `org.gnome.desktop.wm.preferences button-layout` to
`:minimize,maximize,close`. This puts the three actions on the right for windows
that follow GNOME's layout. The app or toolkit still chooses the artwork.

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
