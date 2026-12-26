"""Test the actual hover widget against a synthetic Code client, offscreen."""
import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch

os.environ["QT_QPA_PLATFORM"] = "offscreen"
helper = runpy.run_path(str(Path(__file__).resolve().parents[1] / "configs/vscode/window-controls/hover.py"))

from PySide6.QtCore import QPoint, QRect, Qt
from PySide6.QtGui import QColor, QCursor, QPainter, QPixmap
from PySide6.QtWidgets import QApplication, QLabel

app = QApplication([])


def fixture(scale=1, colours=helper["COLOURS"], highlighted=None, background="#007acc"):
    bar = QPixmap(int(320 * scale), int(150 * scale))
    bar.fill(QColor(background))
    with QPainter(bar) as painter:
        painter.scale(scale, scale)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        painter.setPen(Qt.PenStyle.NoPen)
        for index, (x, colour) in enumerate(zip((205, 251, 297), colours)):
            if index == highlighted:
                hover = "#cf1b34" if index == 2 else "#1a89d1"
                painter.fillRect(x - 23, 0, 46, 35, QColor(hover))
            painter.setBrush(QColor(colour))
            painter.drawEllipse(QPoint(x, 18), 7, 7)
    return bar


class Controls(unittest.TestCase):
    def test_missing_misordered_or_incomplete(self):
        for colours in [(), helper["COLOURS"][:2], helper["COLOURS"][::-1]]:
            self.assertIsNone(helper["locate"](fixture(colours=colours).toImage()))

    def test_tolerant_matches(self):
        for index in (None, 0, 1, 2):
            image = fixture(colours=("#eeae22", "#5bc939", "#e7544a"), highlighted=index).toImage()
            image.setPixelColor(76, 12, QColor("#f1ae1b"))
            layout = helper["locate"](image)
            self.assertEqual(layout, helper["cells"](320, 0, 1))
            self.assertTrue(helper["blue_bar"](image, layout))
        dark = fixture(background="#302b39").toImage()
        self.assertFalse(helper["blue_bar"](dark, layout))

    def test_right_edge_and_seams(self):
        layout = helper["cells"](1600, 0, 1)
        self.assertEqual(layout, (QRect(1462, 0, 46, 35), QRect(1508, 0, 46, 35), QRect(1554, 0, 46, 35)))
        for x, expected in [(1461, None), (1462, 0), (1507, 0), (1508, 1), (1554, 2), (1599, 2), (1600, None)]:
            self.assertEqual(helper["hovered"](layout, QPoint(x, 18)), expected)
        self.assertIsNone(helper["hovered"](layout, QPoint(1577, 35)))

    def test_hover_and_press(self):
        for scale in (1, 1.25, 1.5, 2):
            for fixed in (None, scale):
                with self.subTest(scale=scale, fixed=fixed):
                    self.check_scale(scale, fixed)

    def check_scale(self, scale, fixed):
        bar = QLabel()
        bar.setWindowFlags(Qt.WindowType.FramelessWindowHint)
        bar.setPixmap(fixture(scale, highlighted=2))
        bar.setFixedSize(bar.pixmap().size())
        bar.move(40, 70)
        bar.show()
        app.processEvents()
        pressed = maximized = False
        overlay = helper["Hover"](lambda: (bar.winId(), bar.geometry(), maximized, pressed), fixed)
        self.addCleanup(bar.close)
        self.addCleanup(overlay.hide)
        self.addCleanup(overlay.timer.stop)
        if fixed:
            guard = patch.dict(overlay.tick.__globals__, read_strip=lambda *_: self.fail("Fixed mode read the screen"))
            guard.start()
            self.addCleanup(guard.stop)
        self.assertTrue(overlay.label.windowFlags() & Qt.WindowType.WindowTransparentForInput)
        self.assertTrue(overlay.label.windowFlags() & Qt.WindowType.WindowDoesNotAcceptFocus)
        for x, action in [(205, "hide"), (251, "maximize"), (251, "maximize-toggled"), (297, "close")]:
            maximized = action == "maximize-toggled"
            QCursor.setPos(bar.pos() + QPoint(round(x * scale), round(18 * scale)))
            for pressed in (False, True, False):
                overlay.tick()
                app.processEvents()
                self.assertTrue(overlay.label.isVisible())
                self.assertLessEqual((overlay.label.geometry().center() - QCursor.pos()).manhattanLength(), 4)
                pix = overlay.label.grab().toImage()
                self.assertEqual(pix.pixelColor(0, 0).name(), "#007acc")
                expected = helper["panel"](action, pressed, overlay.label.geometry(), True).toImage()
                self.assertEqual(pix.convertToFormat(expected.format()), expected)
        if not fixed:
            bar.setPixmap(fixture(scale, ()))
            app.processEvents()
            overlay.validate_at = 0
        else:
            overlay.current = lambda: None
        overlay.tick()
        self.assertFalse(overlay.label.isVisible())
        bar.close()
        overlay.timer.stop()
        if fixed:
            guard.stop()


if __name__ == "__main__":
    unittest.main()
