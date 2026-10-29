#!/usr/bin/env python3
"""Ulmaria installer.

  main.py               full-screen installer (live session)
  main.py --windowed    in a 1280x800 window
  main.py --mock        fake disks and a fake install, safe to run anywhere
  main.py --mock --screenshots DIR   render every page to DIR/*.png and quit
"""

import argparse
import json
import os
import sys
from pathlib import Path

from PySide6.QtCore import QSize, QTimer, QUrl, Qt
from PySide6.QtGui import QColor, QFontDatabase, QGuiApplication, QImage, QPainter, QRadialGradient
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuick import QQuickImageProvider

from backend import Backend

HERE = Path(__file__).resolve().parent


class BackgroundProvider(QQuickImageProvider):
    """Soft glowing colour blobs, drawn once with QPainter (works without GPU effects)."""

    def __init__(self):
        super().__init__(QQuickImageProvider.Image)

    def requestImage(self, _id, size, requested):
        w, h = 1920, 1200
        img = QImage(w, h, QImage.Format_RGB32)
        img.fill(QColor("#0e1015"))
        p = QPainter(img)
        p.setRenderHint(QPainter.Antialiasing)
        blobs = [  # x, y, radius, colour, alpha
            (0.15, 0.20, 0.55, "#3a5a9c", 150),
            (0.85, 0.15, 0.45, "#6b4a7e", 120),
            (0.70, 0.90, 0.60, "#2b4678", 140),
            (0.10, 0.95, 0.40, "#4f3b63", 100),
            (0.50, 0.50, 0.35, "#1f3357", 80),
        ]
        for x, y, r, colour, alpha in blobs:
            g = QRadialGradient(x * w, y * h, r * w)
            c = QColor(colour)
            c.setAlpha(alpha)
            g.setColorAt(0.0, c)
            c.setAlpha(0)
            g.setColorAt(1.0, c)
            p.fillRect(img.rect(), g)
        p.end()
        if size is not None:
            size.setWidth(w)
            size.setHeight(h)
        return img


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mock", action="store_true")
    parser.add_argument("--windowed", action="store_true")
    parser.add_argument("--screenshots", metavar="DIR")
    args = parser.parse_args()

    if args.screenshots:
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        os.environ.setdefault("QT_QUICK_BACKEND", "software")
        os.environ.setdefault("MOCK_TICK_MS", "30")   # about 30% done when the "installing" shot is taken
    os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
    # Time animations by the clock, not by frames: with software rendering (VMs, PCs without
    # GPU drivers) frame-based animations crawl and pages ignore clicks while they transition.
    os.environ.setdefault("QSG_USE_SIMPLE_ANIMATION_DRIVER", "1")

    app = QGuiApplication(sys.argv)
    app.setApplicationName("Ulmaria Installer")

    # Fonts ship as fixed instances: Qt on Linux ignores the axes of variable fonts.
    families = {}
    for name, key in (("Rubik-Regular.ttf", "text"), ("Rubik-Medium.ttf", "text"), ("Rubik-SemiBold.ttf", "text"),
                      ("MaterialSymbolsRounded-Outlined.ttf", "icons"),
                      ("MaterialSymbolsRounded-Filled.ttf", "iconsFilled")):
        font_id = QFontDatabase.addApplicationFont(str(HERE / "fonts" / name))
        found = QFontDatabase.applicationFontFamilies(font_id) if font_id >= 0 else []
        families[key] = found[0] if found else ""

    branding = json.loads((HERE / "branding.json").read_text())
    backend = Backend(branding, mock=args.mock)

    engine = QQmlApplicationEngine()
    engine.addImageProvider("bg", BackgroundProvider())
    ctx = engine.rootContext()
    ctx.setContextProperty("backend", backend)
    ctx.setContextProperty("textFont", families["text"])
    ctx.setContextProperty("iconFont", families["icons"])
    ctx.setContextProperty("iconFontFilled", families["iconsFilled"])
    ctx.setContextProperty("startWindowed", bool(args.windowed or args.screenshots))
    engine.load(QUrl.fromLocalFile(str(HERE / "qml" / "Main.qml")))
    if not engine.rootObjects():
        return 1
    window = engine.rootObjects()[0]

    if args.screenshots:
        out = Path(args.screenshots)
        out.mkdir(parents=True, exist_ok=True)
        shots = window.property("screenshotPlan").toVariant()
        state = {"i": 0}

        def step():
            if state["i"] >= len(shots):
                app.quit()
                return
            name, page = shots[state["i"]]
            window.setProperty("demoPage", page)
            QTimer.singleShot(900, lambda: grab(name))

        def grab(name):
            window.grabWindow().save(str(out / f"{name}.png"))
            print(f"saved {out / name}.png")
            state["i"] += 1
            step()

        QTimer.singleShot(500, step)

    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
