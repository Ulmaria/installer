# Ulmaria installer

A full-screen, click-Next installer that runs in Hyprland on the live system. It wipes one disk
and installs Arch Linux with GRUB, systemd, linux-lts, Hyprland and the end4-pC desktop
(illogical-impulse + end4-pC), matching `../architecture.md`.

## Layout

| Path | What it is |
|---|---|
| `app/` | The installer app: Qt Quick (QML) interface + Python backend (PySide6) |
| `app/qml/pages/` | One file per step: Welcome, Language, Time zone, Disk, Account, Extras, Summary, Install, Done |
| `app/branding.json` | Distro name, tagline and welcome-page features |
| `engine/install.sh` | Does the actual install (partition, pacstrap, configure, GRUB, desktop). Run as root by the app |
| `live/` | The live session: Hyprland config that opens the installer, auto-login, launcher |
| `sddm/ulmaria/` | The login screen: an SDDM theme in the same style, installed and enabled by the engine |
| `sddm/preview.py` | Preview the login screen on a Mac without SDDM (`--shots DIR` for screenshots) |
| `iso-x86_64/build-iso.sh` | Builds the real x86_64 ISO with archiso (needs an x86_64 Arch machine) |
| `test-arm/` | ARM test build for Apple Silicon Macs: builds and drives a QEMU VM |

The app talks to the engine through a settings file (mode 600, deleted on start) and reads its
output: `::progress <0-100> <text>` and `::error <text>` lines; everything else is the log.
The engine also writes its log to `/var/log/ulmaria-install.log` on the installed system.

## Preview the interface on a Mac

```bash
cd installer
uv venv -p 3.13 .venv && uv pip install -p .venv/bin/python PySide6-Essentials
.venv/bin/python app/main.py --mock --windowed          # fake disks, fake install
.venv/bin/python app/main.py --mock --screenshots shots # render every page to PNG
```

## Test on the Mac (ARM test build)

Official Arch is x86_64-only, so the Mac test build uses Arch Linux ARM with `linux-aarch64`.
Everything else (app, engine, GRUB on UEFI, Hyprland, end4-pC) is the same code.

```bash
cd installer/test-arm
python3 build-live.py            # once: builds live.qcow2 (~20 min, downloads ~1.5 GB)
python3 build-live.py --patch    # after changing app/, engine/ or live/ (~2 min)
./run-vm.sh live --window        # boot the live installer in a window (blank 40 GB target disk)
./run-vm.sh target --window      # boot what was installed
```

`vmctl.py` (screenshots, clicks, typing, serial shell) and `click-through.sh` automate the same
steps for testing.

## Build the x86_64 ISO

On an x86_64 Arch Linux machine:

```bash
sudo pacman -S --needed archiso
sudo installer/iso-x86_64/build-iso.sh     # -> installer/iso-x86_64/out/ulmaria-*.iso
```

The ISO boots on BIOS and UEFI PCs (Arch's releng profile), logs in to Hyprland and opens the
installer. Old BIOS PCs get GRUB in BIOS mode; UEFI PCs get GRUB in UEFI mode.
