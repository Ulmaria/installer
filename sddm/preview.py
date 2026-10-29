#!/usr/bin/env python3
"""Preview the Ulmaria SDDM theme without SDDM, using stand-ins for SDDM's objects.

  preview.py                      open it in a window (password "demo" logs in)
  preview.py --shots DIR          render screenshots of each state to DIR and quit
  preview.py --background         (re)draw ulmaria/background.jpg
"""
import argparse
import os
import sys
from pathlib import Path

from PySide6.QtCore import (Property, QAbstractListModel, QModelIndex, QObject, QSize, QTimer, QUrl, Qt,
                            Signal, Slot)
from PySide6.QtGui import QColor, QGuiApplication, QImage, QPainter, QRadialGradient
from PySide6.QtQuick import QQuickView

THEME = Path(__file__).resolve().parent / "ulmaria"


def draw_background(path: Path, w=2560, h=1600):
    """The installer's glowing background (app/main.py), saved as an image for SDDM."""
    img = QImage(w, h, QImage.Format_RGB32)
    img.fill(QColor("#0e1015"))
    p = QPainter(img)
    p.setRenderHint(QPainter.Antialiasing)
    for x, y, r, colour, alpha in [(0.15, 0.20, 0.55, "#3a5a9c", 150), (0.85, 0.15, 0.45, "#6b4a7e", 120),
                                   (0.70, 0.90, 0.60, "#2b4678", 140), (0.10, 0.95, 0.40, "#4f3b63", 100),
                                   (0.50, 0.50, 0.35, "#1f3357", 80)]:
        g = QRadialGradient(x * w, y * h, r * w)
        c = QColor(colour)
        c.setAlpha(alpha)
        g.setColorAt(0.0, c)
        c.setAlpha(0)
        g.setColorAt(1.0, c)
        p.fillRect(img.rect(), g)
    p.end()
    img.save(str(path), "JPG", 92)


class ListModel(QAbstractListModel):
    def __init__(self, rows, roles):
        super().__init__()
        self._rows, self._roles = rows, roles
        self._last = 0

    def rowCount(self, parent=QModelIndex()):
        return len(self._rows)

    def data(self, index, role):
        return self._rows[index.row()].get(self._roles[role].decode())

    def roleNames(self):
        return self._roles

    @Property(int, constant=True)
    def lastIndex(self):
        return self._last

    @Property(int, constant=True)
    def count(self):
        return len(self._rows)


class FakeSddm(QObject):
    loginFailed = Signal()
    loginSucceeded = Signal()
    informationMessage = Signal(str)

    @Property(str, constant=True)
    def hostName(self):
        return "alex-pc"

    canPowerOff = Property(bool, lambda self: True, constant=True)
    canReboot = Property(bool, lambda self: True, constant=True)
    canSuspend = Property(bool, lambda self: True, constant=True)

    @Slot(str, str, int)
    def login(self, user, password, session):
        print(f"login {user!r} session {session}")
        QTimer.singleShot(700, self.loginSucceeded.emit if password == "demo" else self.loginFailed.emit)

    @Slot()
    def powerOff(self): print("power off")

    @Slot()
    def reboot(self): print("reboot")

    @Slot()
    def suspend(self): print("suspend")


class FakeKeyboard(QObject):
    changed = Signal()

    def __init__(self):
        super().__init__()
        self._caps, self._current = False, 0

    def _get_caps(self): return self._caps
    def _set_caps(self, v): self._caps = v; self.changed.emit()
    capsLock = Property(bool, _get_caps, _set_caps, notify=changed)

    @Property("QVariant", constant=True)
    def layouts(self):
        return [{"shortName": "us", "longName": "English (US)"}, {"shortName": "fr", "longName": "French"}]

    def _get_cur(self): return self._current
    def _set_cur(self, v): self._current = v; self.changed.emit()
    currentLayout = Property(int, _get_cur, _set_cur, notify=changed)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--shots", metavar="DIR")
    ap.add_argument("--background", action="store_true")
    args = ap.parse_args()
    if args.shots:
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        os.environ.setdefault("QT_QUICK_BACKEND", "software")
    app = QGuiApplication(sys.argv)
    if args.background or not (THEME / "background.jpg").exists():
        draw_background(THEME / "background.jpg")
        if args.background:
            return 0

    roles = {Qt.UserRole + 1: b"name", Qt.UserRole + 2: b"realName", Qt.UserRole + 3: b"icon",
             Qt.UserRole + 4: b"needsPassword"}
    users = ListModel([{"name": "alex", "realName": "Alex Example", "icon": os.environ.get("PREVIEW_AVATAR", ""), "needsPassword": True},
                       {"name": "sam", "realName": "Sam Example", "icon": "", "needsPassword": True}], roles)
    sessions = ListModel([{"name": "Hyprland"}, {"name": "Hyprland (uwsm)"}], {Qt.UserRole + 1: b"name"})
    sddm, keyboard = FakeSddm(), FakeKeyboard()

    view = QQuickView()
    ctx = view.rootContext()
    for name, obj in (("sddm", sddm), ("userModel", users), ("sessionModel", sessions), ("keyboard", keyboard)):
        ctx.setContextProperty(name, obj)
    ctx.setContextProperty("config", {"background": "background.jpg", "clock24h": "true"})
    view.setResizeMode(QQuickView.SizeRootObjectToView)
    view.setSource(QUrl.fromLocalFile(str(THEME / "Main.qml")))
    if view.status() == QQuickView.Error:
        for e in view.errors():
            print(e.toString())
        return 1

    if not args.shots:
        view.resize(1280, 800)
        view.show()
        return app.exec()

    out = Path(args.shots)
    out.mkdir(parents=True, exist_ok=True)
    root = view.rootObject()

    def shot(name):
        view.grabWindow().save(str(out / f"{name}.png"))
        print("saved", name)

    plan = [
        (1300, lambda: (view.resize(1280, 800), view.show())),
        (900, lambda: shot("1-login-1280x800")),
        (100, lambda: root.findChild(QObject, "") and None),
        (100, lambda: keyboard._set_caps(True)),
        (500, lambda: shot("2-capslock")),
        (100, lambda: (keyboard._set_caps(False), sddm.login("alex", "wrong", 0))),
        (1300, lambda: shot("3-wrong-password")),
        (100, lambda: view.resize(1920, 1080)),
        (900, lambda: shot("4-login-1920x1080")),
        (100, lambda: shot_and_quit()),
    ]

    def shot_and_quit():
        view.resize(1600, 1000)
        QTimer.singleShot(600, lambda: (view.grabWindow().save(str(THEME / "preview.png")), app.quit()))

    t = 0
    for delay, action in plan:
        t += delay
        QTimer.singleShot(t, action)
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
