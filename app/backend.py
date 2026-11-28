"""The installer's backend: system information for the pages, and running the install engine."""

import json
import os
import platform
import re
import shlex
import shutil
import subprocess
import tempfile
import zoneinfo
from pathlib import Path

from PySide6.QtCore import Property, QObject, QProcess, QTimer, Signal, Slot

ENGINE = Path(__file__).resolve().parent.parent / "engine" / "install.sh"
ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
USERNAME_RE = re.compile(r"^[a-z_][a-z0-9_-]{0,31}$")
HOSTNAME_RE = re.compile(r"^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$")
MIN_DISK_BYTES = 20 * 1024**3

# Shown when the real lists can't be read (e.g. previewing on macOS).
FALLBACK_LOCALES = ["ar_DZ.UTF-8", "de_DE.UTF-8", "en_GB.UTF-8", "en_US.UTF-8", "es_ES.UTF-8",
                    "fr_FR.UTF-8", "it_IT.UTF-8", "ja_JP.UTF-8", "pt_BR.UTF-8", "zh_CN.UTF-8"]
FALLBACK_LAYOUTS = [("us", "English (US)"), ("gb", "English (UK)"), ("fr", "French"), ("de", "German"),
                    ("es", "Spanish"), ("it", "Italian"), ("ara", "Arabic"), ("jp", "Japanese")]
MOCK_DISKS = [
    {"path": "/dev/nvme0n1", "model": "Samsung SSD 980 PRO", "size": 1000204886016, "kind": "nvme"},
    {"path": "/dev/sda", "model": "WDC WD10EZEX", "size": 1000204886016, "kind": "hdd"},
    {"path": "/dev/sdb", "model": "SanDisk Ultra USB 3.0", "size": 15376000000, "kind": "usb"},
]


def human_size(size: int) -> str:
    units = ["B", "KB", "MB", "GB", "TB"]
    value = float(size)
    for unit in units:
        if value < 1000 or unit == units[-1]:
            return f"{value:.0f} {unit}" if unit in ("B", "KB") or value >= 100 else f"{value:.1f} {unit}"
        value /= 1000
    return f"{size} B"


def live_medium_disk() -> str | None:
    """The disk the live system booted from, so it is never offered as a target."""
    try:
        source = subprocess.run(["findmnt", "-no", "SOURCE", "/run/archiso/bootmnt"],
                                capture_output=True, text=True).stdout.strip()
        if source:
            parent = subprocess.run(["lsblk", "-no", "PKNAME", source],
                                    capture_output=True, text=True).stdout.strip()
            return f"/dev/{parent}" if parent else source
    except FileNotFoundError:
        pass
    return None


def flatten(devices: list[dict]) -> list[dict]:
    """lsblk -J nests partitions as "children" or lists them flat, depending on the columns."""
    out = []
    for dev in devices:
        out.append(dev)
        out.extend(flatten(dev.get("children") or []))
    return out


def disks_in_use(devices: list[dict]) -> set[str]:
    """Disks that are, or have a partition that is, mounted or used as swap."""
    busy = set()
    for dev in flatten(devices):
        if any(m for m in (dev.get("mountpoints") or [])):
            busy.add(dev["path"] if dev.get("type") == "disk" else f"/dev/{dev.get('pkname')}")
    return busy


def read_locales() -> list[str]:
    supported = Path("/usr/share/i18n/SUPPORTED")
    if supported.exists():
        names = [line.split()[0] for line in supported.read_text().splitlines()
                 if line.strip().endswith("UTF-8") and line.split()[0].endswith(".UTF-8")]
        if names:
            return sorted(set(names))
    return FALLBACK_LOCALES


def read_keyboard_layouts() -> list[dict]:
    base = Path("/usr/share/X11/xkb/rules/base.lst")
    layouts = []
    if base.exists():
        in_layouts = False
        for line in base.read_text().splitlines():
            if line.startswith("!"):
                in_layouts = line.strip() == "! layout"
                continue
            if in_layouts and line.strip():
                code, name = line.strip().split(None, 1)
                layouts.append({"code": code, "name": name.strip()})
    if not layouts:
        layouts = [{"code": c, "name": n} for c, n in FALLBACK_LAYOUTS]
    return sorted(layouts, key=lambda l: l["name"].lower())


def read_timezones() -> list[str]:
    zones = [z for z in zoneinfo.available_timezones()
             if "/" in z and not z.startswith(("Etc/", "SystemV/", "US/", "posix/", "right/"))]
    return sorted(zones) + ["UTC"]


class Backend(QObject):
    disksChanged = Signal()
    progressChanged = Signal()
    logLine = Signal(str)
    finished = Signal(bool, str)

    def __init__(self, branding: dict, mock: bool):
        super().__init__()
        self._branding = branding
        self._mock = mock
        self._disks: list[dict] = []
        self._progress = 0
        self._status = ""
        self._process: QProcess | None = None
        self._buffer = ""
        self._error = ""
        self._locales = read_locales()
        self._keyboard_layouts = read_keyboard_layouts()
        self._timezones = read_timezones()
        self.refreshDisks()

    # ---------------------------------------------------------------- static info
    @Property("QVariant", constant=True)
    def branding(self):
        return self._branding

    @Property(bool, constant=True)
    def mock(self):
        return self._mock

    @Property(str, constant=True)
    def arch(self):
        return platform.machine()

    @Property(str, constant=True)
    def firmware(self):
        if self._mock:
            return "UEFI"
        return "UEFI" if os.path.isdir("/sys/firmware/efi") else "BIOS"

    # These lists are read once and cached: QML reads a list property element by element
    # (e.g. in .map()), calling the getter each time, so rebuilding it per call froze pages.
    @Property("QVariant", constant=True)
    def locales(self):
        return self._locales

    @Property("QVariant", constant=True)
    def keyboardLayouts(self):
        """[{code, name}] from XKB's list of layouts."""
        return self._keyboard_layouts

    @Property("QVariant", constant=True)
    def timezones(self):
        return self._timezones

    @Property(str, constant=True)
    def defaultTimezone(self):
        try:
            link = os.readlink("/etc/localtime")
            return link.split("zoneinfo/", 1)[1]
        except (OSError, IndexError):
            return "UTC"

    # ---------------------------------------------------------------- disks
    @Property("QVariant", notify=disksChanged)
    def disks(self):
        return self._disks

    @Slot()
    def refreshDisks(self):
        if self._mock:
            raw = MOCK_DISKS
        else:
            raw = []
            try:
                out = subprocess.run(
                    ["lsblk", "-J", "-b", "-o", "PATH,PKNAME,SIZE,MODEL,TYPE,TRAN,ROTA,RO,MOUNTPOINTS"],
                    capture_output=True, text=True, check=True).stdout
                devices = json.loads(out).get("blockdevices", [])
                skip = disks_in_use(devices) | {live_medium_disk()}   # e.g. the disk the live system runs from
                for dev in flatten(devices):
                    if dev.get("type") != "disk" or dev.get("ro") or dev["path"] in skip:
                        continue
                    if dev["path"].startswith(("/dev/zram", "/dev/loop", "/dev/sr")):
                        continue
                    tran = (dev.get("tran") or "").lower()
                    kind = ("usb" if tran == "usb" else "nvme" if tran == "nvme"
                            else "hdd" if dev.get("rota") else "ssd")
                    model = (dev.get("model") or "").strip()
                    if tran == "virtio" or dev["path"].startswith("/dev/vd"):
                        kind, model = "ssd", model or "Virtual disk"
                    raw.append({"path": dev["path"], "model": model,
                                "size": int(dev["size"]), "kind": kind})
            except (OSError, subprocess.CalledProcessError, ValueError):
                raw = []
        self._disks = [dict(d, sizeText=human_size(d["size"]),
                            model=d["model"] or "Disk",
                            usable=d["size"] >= MIN_DISK_BYTES) for d in raw]
        self.disksChanged.emit()

    # ---------------------------------------------------------------- validation
    @Slot(str, result=str)
    def usernameError(self, name: str) -> str:
        if not name:
            return "Choose a username."
        if not USERNAME_RE.match(name):
            return "Use lowercase letters, digits, - and _, starting with a letter."
        if name in ("root", "bin", "daemon", "nobody", "sys", "sudo", "wheel"):
            return "This name is reserved by the system."
        return ""

    @Slot(str, result=str)
    def hostnameError(self, name: str) -> str:
        if not name:
            return "Give this computer a name."
        if not HOSTNAME_RE.match(name):
            return "Use letters, digits and -, without spaces."
        return ""

    @Slot(str, result=str)
    def suggestUsername(self, full_name: str) -> str:
        first = (full_name.strip().split() or [""])[0].lower()
        first = re.sub(r"[^a-z0-9_-]", "", first)
        return first if first and first[0].isalpha() else ""

    # ---------------------------------------------------------------- keyboard preview
    @Slot(str)
    def previewKeyboard(self, code: str):
        """Switch the live session's layout so the user can try it."""
        if self._mock or not shutil.which("hyprctl"):
            return
        subprocess.Popen(["hyprctl", "keyword", "input:kb_layout", code],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    # ---------------------------------------------------------------- installing
    @Property(int, notify=progressChanged)
    def progress(self):
        return self._progress

    @Property(str, notify=progressChanged)
    def status(self):
        return self._status

    def _set_progress(self, value: int, status: str):
        self._progress = max(self._progress, min(100, value))
        self._status = status
        self.progressChanged.emit()

    @Property(bool, constant=True)
    def oldCpu(self):
        """True on an x86_64 processor without SSE4.2 (but with CMPXCHG16B): the official builds
        of Bun-based tools can't run on it, the legacy-cpu-agents builds can."""
        if platform.machine() != "x86_64":
            return False
        try:
            with open("/proc/cpuinfo") as f:
                flags = next((line for line in f if line.startswith("flags")), "").split()
        except OSError:
            return False
        return bool(flags) and "sse4_2" not in flags and "cx16" in flags

    @Property(bool, constant=True)
    def lowPower(self):
        """True on a PC with under 6 GB of memory: fast mode is then suggested."""
        try:
            with open("/proc/meminfo") as f:
                return int(f.readline().split()[1]) < 6 * 1024 * 1024
        except (OSError, ValueError, IndexError):
            return False

    @Slot("QVariant")
    def startInstall(self, settings):
        settings = settings.toVariant() if hasattr(settings, "toVariant") else dict(settings)
        self._progress, self._status, self._error = 0, "Starting", ""
        self.progressChanged.emit()
        if self._mock:
            self._mock_install()
            return

        env = {
            "DISK": settings["disk"], "HOSTNAME": settings["hostname"],
            "USERNAME": settings["username"], "FULLNAME": settings.get("fullName", ""),
            "PASSWORD": settings["password"], "LOCALE": settings["locale"],
            "KEYBOARD": settings["keyboard"], "TIMEZONE": settings["timezone"],
            "DISTRO_NAME": self._branding.get("name", "Ulmaria"),
            "INSTALL_DESKTOP": "1",
            "ENCRYPT": "1" if settings.get("encrypt", True) else "0",
            "FAST_MODE": "1" if settings.get("fastMode", False) else "0",
            "INSTALL_LEGACY_AGENTS": "1" if settings.get("legacyAgents", False) else "0",
            "INSTALL_YAY": "1" if settings.get("yay", True) else "0",
            "INSTALL_BLACKARCH": "1" if settings.get("blackarch", False) else "0",
        }
        fd, path = tempfile.mkstemp(prefix="installer-", suffix=".env")
        with os.fdopen(fd, "w") as f:   # mkstemp creates it with mode 600
            for key, value in env.items():
                f.write(f"{key}={shlex.quote(str(value))}\n")

        program, args = "bash", [str(ENGINE), path]
        if os.geteuid() != 0:
            program, args = "sudo", ["-n", "bash", str(ENGINE), path]
        self._process = QProcess(self)
        self._process.setProcessChannelMode(QProcess.MergedChannels)
        self._process.readyReadStandardOutput.connect(self._read_output)
        self._process.finished.connect(self._process_finished)
        self._process.start(program, args)

    def _read_output(self):
        self._buffer += bytes(self._process.readAllStandardOutput()).decode(errors="replace")
        *lines, self._buffer = self._buffer.split("\n")
        for raw in lines:
            line = ANSI.sub("", raw).rstrip("\r")
            if line.startswith("::progress "):
                parts = line.split(" ", 2)
                self._set_progress(int(parts[1]), parts[2] if len(parts) > 2 else self._status)
            elif line.startswith("::error "):
                self._error = line[len("::error "):]
                self.logLine.emit("ERROR: " + self._error)
            elif line:
                self.logLine.emit(line)

    def _process_finished(self, code, _status):
        ok = code == 0 and self._progress >= 100
        self.finished.emit(ok, "" if ok else (self._error or f"The installer stopped (exit code {code})."))

    def _mock_install(self):
        steps = [(4, "Preparing the disk"), (6, "Encrypting the disk"), (7, "Formatting partitions"), (10, "Installing the base system"),
                 (36, "Configuring the system"), (40, "Creating your account"), (46, "Installing the GRUB bootloader"),
                 (50, "Installing the yay AUR helper"), (57, "Installing the desktop (this is the longest step)"),
                 (91, "Installing the end4-pC shell"), (96, "Finishing up"), (100, "Done")]
        state = {"value": 0, "i": 0}
        timer = QTimer(self)

        def tick():
            state["value"] += 1
            while state["i"] < len(steps) and steps[state["i"]][0] <= state["value"]:
                self._status = steps[state["i"]][1]
                self.logLine.emit(f"[mock] {self._status}")
                state["i"] += 1
            self._set_progress(state["value"], self._status)
            if state["value"] >= 100:
                timer.stop()
                self.finished.emit(True, "")

        timer.timeout.connect(tick)
        timer.start(int(os.environ.get("MOCK_TICK_MS", "120")))

    @Slot()
    def reboot(self):
        if self._mock:
            self.logLine.emit("[mock] reboot")
            return
        subprocess.Popen(["systemctl", "reboot"])
