"""Optional, click-through MacTahoe hover preview for unmodified desktop Code."""
import argparse
import os
from pathlib import Path
import signal
import sys
import threading
from functools import lru_cache
from time import monotonic

# Use one coordinate space for native client bounds and the captured pixels.
os.environ["QT_ENABLE_HIGHDPI_SCALING"] = "0"
from PySide6.QtCore import QRect, Qt, QTimer
from PySide6.QtGui import QColor, QCursor, QImage, QPainter, QPainterPath, QPixmap
from PySide6.QtWidgets import QApplication, QLabel

ASSETS = Path(__file__).resolve().with_name("xfwm4")  # standalone preview
if not ASSETS.is_dir():
    ASSETS = Path(__file__).resolve().parents[3] / "home-dir/.local/share/themes/MacTahoe-Dark-blue-hdpi/xfwm4"
COLOURS = ("#f1ae1b", "#59c837", "#e9524a")
ACTIONS = ("hide", "maximize", "close")


# The Windows screenshot has a 35 px bar and 46 px cells. The disc centre is
# 18 px down. Use exclusive right/bottom edges for hit testing at cell seams.
PITCH, HEIGHT = 46, 35
BLUE = "#007acc"
RGB = tuple(tuple(bytes.fromhex(c[1:])) for c in COLOURS)


def near(pixel, target, tolerance=36):
    return all(abs(a - b) <= tolerance for a, b in zip(pixel, target))


def cells(right, top, scale):
    edges = [right - round(k * PITCH * scale) for k in (3, 2, 1, 0)]
    return tuple(QRect(x, top, end - x, round(HEIGHT * scale)) for x, end in zip(edges, edges[1:]))


def locate(image):
    """Match three aligned discs. Ignore stray matching pixels in other icons."""
    rgb = image.convertToFormat(QImage.Format.Format_RGB888)
    raw, stride = rgb.constBits(), rgb.bytesPerLine()
    width, height = rgb.width(), rgb.height()
    # Sample a coarse grid, then find connected groups. Colour management,
    # font rasterization and compression can all shift the palette slightly.
    samples = [set(), set(), set()]
    for y in range(1, min(height, 83), 2):
        for x in range(width - 1, max(-1, width - 501), -2):
            pos = y * stride + 3 * x
            r, g, b = raw[pos], raw[pos + 1], raw[pos + 2]
            if b > 110 or (r < 190 and g < 155):
                continue
            i = 1 if r < 150 else 0 if g > 130 else 2
            if near((r, g, b), RGB[i]):
                samples[i].add((x, y))

    def groups(points):
        while points:
            chunk = [points.pop()]
            for x, y in chunk:
                for p in ((x-2, y), (x+2, y), (x, y-2), (x, y+2)):
                    if p in points:
                        points.remove(p)
                        chunk.append(p)
            if len(chunk) < 5:
                continue
            xs, ys = zip(*chunk)
            w, h = max(xs) - min(xs) + 2, max(ys) - min(ys) + 2
            if 5 <= w <= 60 and abs(h - w) <= max(4, w / 3):
                yield (min(xs) + max(xs)) / 2 + 0.5, (min(ys) + max(ys)) / 2 + 0.5, w

    yellow, green, red = [list(groups(s)) for s in samples]
    found = []
    for ax, ay, ad in yellow:
        for cx, cy, cd in red:
            pitch = (cx - ax) / 2
            if not 23 <= pitch <= 184 or abs(ay - cy) > 3:
                continue
            for bx, by, bd in green:
                if abs(bx - ax - pitch) > 2.5 or abs(ay - by) > 3:
                    continue
                if not all(0.16 * pitch <= d <= 0.44 * pitch for d in (ad, bd, cd)):
                    continue
                scale = pitch / PITCH
                right = round(cx + pitch / 2)
                top = round(sorted((ay, by, cy))[1] - 18 * scale)
                if not (-2 <= width - right <= 12 * scale and -3 <= top <= 12 * scale):
                    continue
                if abs(right - width) <= 2:
                    right = width
                if abs(top) <= 2:
                    top = 0
                # Snap minor sampling errors at ordinary DPI and zoom levels.
                if abs(pitch - round(scale * 4) * PITCH / 4) <= 1:
                    scale = round(scale * 4) / 4
                found.append(cells(right, top, scale))
    return found[0] if len(found) == 1 else None


def hovered(layout, point):
    return next((i for i, cell in enumerate(layout) if cell.contains(point)), None)


def blue_bar(image, layout):
    # Only cover the rectangular highlight on the confirmed solid blue bar.
    # Preserve custom backgrounds by drawing just the circle elsewhere.
    # The OS can still be showing the previous cell's red hover background.
    samples = (image.pixelColor(cell.center().x(), cell.top() + 3).getRgb() for cell in layout)
    return sum(near(sample, (0, 122, 204), tolerance=11) for sample in samples) >= 2


@lru_cache(maxsize=32)
def sprite(action, state, size):
    tile = QPixmap(str(ASSETS / f"{action}-{state}.png"))
    if tile.width() != 36 or tile.height() != 42:
        raise ValueError(f"Missing or unexpected MacTahoe asset for {action}-{state}")
    # Clip off XFWM's solid header background. Keep the original artwork.
    result = QPixmap(size, size)
    result.fill(Qt.GlobalColor.transparent)
    with QPainter(result) as painter:
        painter.setRenderHint(QPainter.RenderHint.SmoothPixmapTransform)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        clip = QPainterPath()
        clip.addEllipse(0, 0, size, size)
        painter.setClipPath(clip)
        painter.drawPixmap(result.rect(), tile, QRect(8, 11, 20, 20))
    return result


class X11:
    def __init__(self):
        from Xlib import display, error
        self.error = error.XError
        self.display = display.Display()
        self.root = self.display.screen().root
        self.active, self.state, self.max_h, self.max_v, self.full = [
            self.display.intern_atom("_NET_" + name) for name in
            ("ACTIVE_WINDOW", "WM_STATE", "WM_STATE_MAXIMIZED_HORZ", "WM_STATE_MAXIMIZED_VERT", "WM_STATE_FULLSCREEN")]

    def current(self):
        from Xlib import X, Xatom
        try:
            active = self.root.get_full_property(self.active, Xatom.WINDOW)
            if not active or not len(active.value) or not active.value[0]:
                return None
            win = self.display.create_resource_object("window", int(active.value[0]))
            if "code" not in [s.lower() for s in win.get_wm_class() or ()]:
                return None
            bounds = win.get_geometry()
            pos = self.root.translate_coords(win, 0, 0)
            prop = win.get_full_property(self.state, Xatom.ATOM)
            states = set(prop.value) if prop else set()
            if self.full in states:
                return None
            pressed = bool(self.root.query_pointer().mask & X.Button1Mask)
            return win.id, QRect(pos.x, pos.y, bounds.width, bounds.height), {self.max_h, self.max_v} <= states, pressed
        except self.error:  # Closed or unmapped between requests.
            return None


def windows():
    import ctypes as ct
    from ctypes import wintypes as w
    user, kernel = ct.windll.user32, ct.windll.kernel32
    user.GetForegroundWindow.restype = w.HWND
    user.GetAsyncKeyState.restype = w.SHORT
    kernel.OpenProcess.restype = w.HANDLE
    kernel.QueryFullProcessImageNameW.argtypes = [w.HANDLE, w.DWORD, w.LPWSTR, ct.POINTER(w.DWORD)]

    def current():
        hwnd = w.HWND(user.GetForegroundWindow())
        if not hwnd or user.IsIconic(hwnd):
            return None
        pid = w.DWORD()
        user.GetWindowThreadProcessId(hwnd, ct.byref(pid))
        process = w.HANDLE(kernel.OpenProcess(0x1000, False, pid))  # limited query
        if not process:
            return None
        try:
            path = ct.create_unicode_buffer(32768)
            length = w.DWORD(len(path))
            if (not kernel.QueryFullProcessImageNameW(process, 0, path, ct.byref(length))
                    or Path(path.value).name.lower() != "code.exe"):
                return None
        finally:
            kernel.CloseHandle(process)
        pos, rect = w.POINT(), w.RECT()
        if not user.GetClientRect(hwnd, ct.byref(rect)) or not user.ClientToScreen(hwnd, ct.byref(pos)):
            return None
        return (hwnd.value, QRect(pos.x, pos.y, rect.right, rect.bottom),
                bool(user.IsZoomed(hwnd)), bool(user.GetAsyncKeyState(1) & 0x8000))
    return current


def panel(action, pressed, cell, paint_blue):
    """Return the actual overlay pixmap, including the matching blue backdrop."""
    size = round(cell.width() * 14 / PITCH)
    icon = sprite(action, "pressed" if pressed else "prelight", size)
    result = QPixmap(cell.size())
    result.fill(QColor(BLUE) if paint_blue else Qt.GlobalColor.transparent)
    with QPainter(result) as painter:
        painter.drawPixmap(round((cell.width() - size) / 2),
                           round(cell.width() * 18 / PITCH - size / 2), icon)
    return result


def read_strip(screen, wid, bounds):
    """Read just the visible part of the top right corner. Return global origin."""
    area = QRect(bounds.right() + 1 - min(bounds.width(), 540), bounds.top(),
                 min(bounds.width(), 540), min(bounds.height(), 90))
    area = area.intersected(screen.geometry())
    if area.isEmpty():
        return None
    # On Windows a GPU-rendered window can return an empty client bitmap.
    # Sample visible desktop pixels instead, relative to this monitor.
    desktop = QApplication.platformName() == "windows"
    offset = area.topLeft() - (screen.geometry() if desktop else bounds).topLeft()
    pix = screen.grabWindow(0 if desktop else wid, offset.x(), offset.y(), area.width(), area.height())
    if pix.isNull():
        return None
    image = pix.toImage()
    if image.size() != area.size():
        image = image.scaled(area.size())
    return image, area.topLeft()


class Hover:
    def __init__(self, current, fixed=None, verbose=False):
        self.current, self.fixed, self.verbose = current, fixed, verbose
        self.key = self.shown = self.message = None
        self.validate_at = 0
        self.label = QLabel()
        flags = Qt.WindowType
        style = (flags.Tool | flags.FramelessWindowHint | flags.WindowStaysOnTopHint |
                 flags.WindowTransparentForInput | flags.WindowDoesNotAcceptFocus)
        if QApplication.platformName() == "xcb":
            style |= flags.X11BypassWindowManagerHint
        self.label.setWindowFlags(style)
        self.label.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)
        self.label.setAttribute(Qt.WidgetAttribute.WA_ShowWithoutActivating)
        self.label.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.timer = QTimer()
        self.timer.timeout.connect(self.tick)
        self.timer.start(50)

    def report(self, message):
        if self.verbose and message != self.message:
            print(message, flush=True)
            self.message = message

    def hide(self, reason="Code active. Waiting for the pointer at the controls."):
        if self.shown is not None:
            self.label.hide()
        self.shown = self.key = None
        self.timer.setInterval(45)
        self.report(reason)

    def tick(self):
        active = self.current()
        if not active:
            return self.hide("Waiting for a foreground VS Code window.")
        wid, bounds, maximized, pressed = active
        pointer = QCursor.pos()
        screen = QApplication.screenAt(pointer)
        if not screen or bounds.width() < 210 or bounds.height() < 100:
            return self.hide()
        if maximized:
            # The invisible resize border can extend past the desktop edge.
            bounds = bounds.intersected(screen.geometry())
        if (not bounds.contains(pointer) or bounds.right() - pointer.x() >= 540
                or pointer.y() - bounds.top() >= 90):
            return self.hide()
        key = wid, bounds, maximized
        if key != self.key:
            if self.shown:
                self.hide()
            if self.fixed:
                self.layout = cells(bounds.right() + 1, bounds.top(), self.fixed)
                self.paint_blue = True
            else:
                strip = read_strip(screen, wid, bounds)
                if not strip:
                    return self.hide("Could not read title bar. For the blue 100% layout use --fixed.")
                image, origin = strip
                layout = locate(image)
                if not layout:
                    return self.hide("No MacTahoe match. For the blue 100% layout use --fixed.")
                self.layout = tuple(cell.translated(origin) for cell in layout)
                self.paint_blue = blue_bar(image, layout)
            self.key = key
            self.timer.setInterval(16)
            self.validate_at = monotonic() + 0.4
        elif not self.fixed and monotonic() >= self.validate_at:
            strip = read_strip(screen, wid, bounds)
            if not strip:
                return self.hide()
            image, origin = strip
            for i, cell in enumerate(self.layout):
                if self.shown and i == self.shown[0]:
                    continue
                pos = cell.center() - origin
                if not image.valid(pos) or not near(image.pixelColor(pos).getRgb()[:3], RGB[i]):
                    return self.hide("Title bar changed. Checking position again.")
            self.validate_at = monotonic() + 0.4

        index = hovered(self.layout, pointer)
        if index is None:
            return self.hide()
        if self.shown == (index, pressed):
            return
        cell = self.layout[index]
        action = "maximize-toggled" if index == 1 and maximized else ACTIONS[index]
        self.label.setPixmap(panel(action, pressed, cell, self.paint_blue))
        self.label.setFixedSize(cell.size())
        self.label.move(cell.topLeft())
        self.label.show()
        self.shown = index, pressed
        self.report(f"{action} {'pressed' if pressed else 'hover'} at {cell.x()},{cell.y()}")


class HostControl:
    """Pause when this window loses focus. Exit when the host pipe closes."""
    def __init__(self, app, hover):
        self.app, self.hover = app, hover
        self.state = b"1"
        self.timer = QTimer()
        self.timer.timeout.connect(self.sync)
        self.timer.start(40)
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        try:
            while data := os.read(0, 256):
                self.state = data[-1:]
        except OSError:
            pass
        finally:
            self.state = b""

    def sync(self):
        if not self.state:
            self.app.quit()
        elif self.state == b"0" and self.hover.timer.isActive():
            self.hover.hide()
            self.hover.timer.stop()
        elif self.state == b"1" and not self.hover.timer.isActive():
            self.hover.timer.start(45)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixed", type=float, nargs="?", const=1.0, metavar="SCALE",
                        help="Blue 46 × 35 Code buttons. No screen reads. Default scale 1.")
    parser.add_argument("--debug", action="store_true", help="Print match and hover status.")
    parser.add_argument("--managed", action="store_true", help=argparse.SUPPRESS)
    options = parser.parse_args()
    if options.fixed is not None and not 0.65 <= options.fixed <= 2.5:
        parser.error("Use a scale between 0.65 and 2.5.")
    if sys.platform.startswith("linux") and os.environ.get("XDG_SESSION_TYPE") != "x11":
        sys.exit("On Linux, run from a GNOME X11 session.")
    app = QApplication([sys.argv[0]])
    if app.platformName() == "windows":
        current = windows()
    elif app.platformName() == "xcb":
        current = X11().current
    else:
        sys.exit("Requires a Windows desktop or an X11 session.")
    # Fail visibly on an incomplete extraction before starting the timer.
    for action in (*ACTIONS, "maximize-toggled"):
        for state in ("prelight", "pressed"):
            sprite(action, state, 14)
    app.setQuitOnLastWindowClosed(False)
    hover = Hover(current, options.fixed, options.debug)
    if options.managed:
        hover.host = HostControl(app, hover)
    signal.signal(signal.SIGINT, lambda *_: app.quit())
    mode = f"fixed blue, scale {options.fixed:g}" if options.fixed else "automatic"
    status = "Managed by VS Code." if options.managed else "Focus Code. Ctrl+C here to stop."
    print(f"MacTahoe Hover 1.2 ({mode}). {status}", flush=True)
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
