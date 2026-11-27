# Ulmaria installer

A full-screen, click-Next installer that runs in Hyprland on the live system. It wipes one disk
and installs Arch Linux with GRUB, systemd, linux-lts, Hyprland and the end4-pC desktop
(illogical-impulse + end4-pC), matching `../architecture.md`.

The installed system is set up security and privacy first: encrypted disk (LUKS2, on by
default), btrfs with snapshots around every update, Secure Boot signing, a firewall, AppArmor,
kernel hardening, private networking with encrypted DNS, and the desktop's background internet
use switched off. `system/usr/share/doc/ulmaria/SECURITY.md` describes every part; on an
installed system `sudo ulmaria-check` verifies it.

## Layout

| Path | What it is |
|---|---|
| `app/` | The installer app: Qt Quick (QML) interface + Python backend (PySide6) |
| `app/qml/pages/` | One file per step: Welcome, Language, Time zone, Disk, Account, Extras, Summary, Install, Done |
| `app/branding.json` | Distro name, tagline and welcome-page features |
| `engine/install.sh` | Does the actual install (partition, pacstrap, configure, GRUB, desktop). Run as root by the app |
| `system/` | Files copied onto the installed system as they are: firewall, sysctl, network privacy, `ulmaria-check`, the security guide |
| `pins.env` | Exact versions of everything fetched from outside Arch's signed repositories |
| `tests/` | Installs in a VM and checks the result; run by `.github/workflows/ci.yml` |
| `tools/make-signing-key.sh` | One-time setup so ISO releases are signed |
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

## Tests

Every push runs `.github/workflows/ci.yml`: lint, a render of every installer page, and four
real installs in VMs (BIOS and UEFI, each encrypted and not) plus one with the desktop. Each
installed system is then started and `ulmaria-check` runs on it; the UEFI ones with a TPM chip
must start with Secure Boot enforcing. Jobs run side by side and don't stop each other; after a fix,
`gh run rerun <run id> --failed` repeats only the jobs that failed. The desktop's packages are
built once per `pins.env` and cached.

The same test on an x86_64 Linux machine with QEMU, OVMF, `cloud-localds` and `python3-pexpect`:

```bash
tests/install-in-vm.sh uefi 1 0      # firmware, encrypt, desktop
tests/boot-and-check.py uefi 1
```

## Build the x86_64 ISO

On an x86_64 Arch Linux machine:

```bash
sudo pacman -S --needed archiso
sudo installer/iso-x86_64/build-iso.sh     # -> installer/iso-x86_64/out/ulmaria-*.iso
```

Releases built by the workflow are signed. To check a download (the key's fingerprint is
`DBA6 3D22 30AC F635 8206  E2F7 1054 9715 AFA0 0890`):

```bash
gpg --import signing-key.asc                 # from this repository
gpg --verify SHA256SUMS.asc SHA256SUMS       # "Good signature from Ulmaria ISO signing key"
sha256sum -c SHA256SUMS                      # the ISO matches the signed checksum
```

The ISO boots on BIOS and UEFI PCs (Arch's releng profile), logs in to Hyprland and opens the
installer. Old BIOS PCs get GRUB in BIOS mode; UEFI PCs get GRUB in UEFI mode.
