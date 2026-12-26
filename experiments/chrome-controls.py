#!/usr/bin/env python3
"""Opt-in X11 preview. Paint only over verified Chrome caption buttons."""
import math
import os
import signal
import sys
from collections import deque

# Accept en-US and en-GB accessibility labels. Never infer buttons from tab positions.
LABELS = {"minimize": 0, "minimise": 0, "maximize": 1, "maximise": 1,
          "restore": 1, "close": 2}
COLOURS = ("f1ae1b", "59c837", "e9524a")


def centres(window, buttons):
    """Require one compact, aligned group in the top right of the active window."""
    left, top, width, height = window
    if width < 210 or height < 100:
        return None
    points = {}
    for index, (x, y, w, h) in buttons:
        cx, cy = x + w // 2, y + h // 2
        if not (18 <= w <= 80 and 18 <= h <= 72 and
                left + width - 220 <= cx < left + width and top + 8 <= cy <= top + 70):
            continue
        if index in points:
            return None
        points[index] = (cx, cy)
    if len(points) != 3:
        return None
    a, b, c = (points[i] for i in range(3))
    if (max(a[1], b[1], c[1]) - min(a[1], b[1], c[1]) > 3 or
            not 18 <= b[0] - a[0] <= 72 or not 18 <= c[0] - b[0] <= 72 or
            abs((c[0] - b[0]) - (b[0] - a[0])) > 14 or
            not 8 <= left + width - c[0] <= 60):
        return None
    return a, b, c


def children(node):
    for i in range(min(node.get_child_count(), 64)):
        child = node.get_child_at_index(i)
        if child is not None:
            yield child


def find_controls(ax, pid, geometry):
    # Inspect browser UI only. Skip documents, pages, tabs and toolbars.
    role = ax.Role
    containers = {role.FRAME, role.WINDOW, role.PANEL, role.ROOT_PANE, role.FILLER,
                  role.TITLE_BAR, role.LAYERED_PANE, role.GROUPING, role.SECTION,
                  role.REDUNDANT_OBJECT, role.UNKNOWN}
    for app in children(ax.get_desktop(0)):
        if app.get_process_id() != pid:
            continue
        for frame in children(app):
            if frame.get_role() not in (role.FRAME, role.WINDOW):
                continue
            if not frame.get_state_set().contains(ax.StateType.ACTIVE):
                continue
            queue = deque([frame])
            buttons = []
            for _ in range(160):
                if not queue:
                    break
                node = queue.popleft()
                kind = node.get_role()
                if kind in containers:
                    queue.extend(children(node))
                elif kind == role.PUSH_BUTTON:
                    name = (node.get_name() or "").lower().removesuffix(" window")
                    if name in LABELS and node.get_state_set().contains(ax.StateType.SHOWING):
                        box = node.get_extents(ax.CoordType.SCREEN)
                        buttons.append((LABELS[name], (box.x, box.y, box.width, box.height)))
            return centres(geometry, buttons)
    return None


def main():
    if os.environ.get("XDG_SESSION_TYPE") != "x11" or not os.environ.get("DISPLAY"):
        sys.exit("Run this preview from an X11 desktop session.")
    import cairo
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("Wnck", "3.0")
    gi.require_version("Atspi", "2.0")
    gi.require_foreign("cairo")
    from gi.repository import Atspi, GLib, Gtk, Wnck

    screen = Wnck.Screen.get_default()
    screen.force_update()
    overlay = Gtk.Window(type=Gtk.WindowType.POPUP)
    display = overlay.get_screen()
    if not display.is_composited() or not display.get_rgba_visual() or overlay.get_scale_factor() != 1:
        sys.exit("This preview requires a composited desktop with GTK scale 1.")
    overlay.set_visual(display.get_rgba_visual())
    overlay.set_app_paintable(True)
    overlay.set_accept_focus(False)
    overlay.set_focus_on_map(False)
    overlay.realize()
    overlay.get_window().set_pass_through(True)
    overlay.input_shape_combine_region(cairo.Region())
    points = None

    def draw(widget, cr):
        cr.set_operator(cairo.OPERATOR_CLEAR)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        if points:
            for (x, y), colour in zip(points, COLOURS):
                cr.arc(x - points[0][0] + 10, y - points[0][1] + 12, 9, 0, math.tau)
                cr.set_source_rgb(*(channel / 255 for channel in bytes.fromhex(colour)))
                cr.fill()
        return True

    overlay.connect("draw", draw)
    Atspi.init()
    Atspi.set_timeout(200, 500)
    last = None
    retries = 0

    def update():
        nonlocal last, points, retries
        win = screen.get_active_window()
        key = None
        if (win and not win.is_fullscreen() and not win.is_minimized()
                and win.get_window_type() == Wnck.WindowType.NORMAL
                and (win.get_class_group_name() or "").lower() in
                {"google-chrome", "google-chrome-stable", "chromium"} and win.get_pid() > 0):
            key = (win.get_xid(), win.get_pid(), tuple(win.get_geometry()), win.is_maximized())
        if key != last:
            overlay.hide()
            points = None
            last, retries = key, 0
            return True  # let Chrome finish layout before measuring
        if not key or points or retries >= 5:
            return True
        retries += 1
        try:
            points = find_controls(Atspi, key[1], key[2])
        except GLib.Error:
            points = None
        if points:
            overlay.move(points[0][0] - 10, points[0][1] - 12)
            overlay.resize(points[2][0] - points[0][0] + 20, 24)
            overlay.show()
            overlay.queue_draw()
            print("Matched Chrome controls at", points, flush=True)
        elif retries == 5:
            print("No verified control group. Leaving Chrome unchanged. Refocus to retry.", flush=True)
        return True

    GLib.timeout_add(150, update)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, Gtk.main_quit)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, Gtk.main_quit)
    print("Focus an English-language Chrome window. Press Ctrl+C here to stop.", flush=True)
    Gtk.main()
    overlay.destroy()
    Atspi.exit()


if __name__ == "__main__":
    main()
