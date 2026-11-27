# Ulmaria security and privacy

What the installer sets up, why, and how to change each part. To check that everything is
in place on this computer:

    sudo ulmaria-check

## 1. Disk encryption

The whole system, your files and swap are inside one LUKS2-encrypted volume; you type its
passphrase at every start. `/boot` (GRUB, kernels) is a separate, unencrypted 1 GiB partition.

- The passphrase is the account password you chose in the installer. Changing your account
  password later does **not** change it. To change it: `sudo cryptsetup luksChangeKey /dev/<partition>`
  (`lsblk -f` shows the partition with type `crypto_LUKS`).
- The passphrase prompt uses the console keymap in `/etc/vconsole.conf`. If your layout has no
  console keymap of the same name, the prompt uses a US layout.
- There is no recovery key. Add a second passphrase with `sudo cryptsetup luksAddKey /dev/<partition>`
  and keep it somewhere safe.

## 2. Boot protection

- **GRUB password.** Starting the system needs no GRUB password. Editing a boot entry or opening
  GRUB's command line asks for your user name and account password (typed on a US layout).
  It is set in `/etc/grub.d/01_ulmaria_password`; after changing it run
  `sudo grub-mkconfig -o /boot/grub/grub.cfg`.
- **Secure Boot (UEFI PCs).** The installer creates signing keys for this computer (`sbctl`) and
  signs GRUB and the kernels; a pacman hook signs them again after updates. The keys can only
  be put into the firmware while it is in *setup mode*:
  1. Open the firmware settings, find Secure Boot, and choose "reset to setup mode" or
     "clear keys".
  2. Start Ulmaria and run `sudo sbctl enroll-keys --microsoft`, then `sudo sbctl status`.
  3. Restart and switch Secure Boot on in the firmware settings if it isn't already.
  If the firmware was already in setup mode during the install, this was done for you.
  **Only do this on a PC with a TPM chip** (`ls /sys/class/tpm` shows `tpm0`): without one,
  GRUB cannot start while Secure Boot is on. The installer skips enrolling on such PCs.
- **Limit:** Secure Boot verifies GRUB and the kernel, not the boot image (initramfs) or GRUB's
  configuration on `/boot`. Someone with repeated physical access could still tamper with those.

## 3. Software sources

- Arch packages are signature-checked by pacman, as always.
- Everything else the installer fetches is pinned to an exact version in `/etc/ulmaria/pins.env`:
  the illogical-impulse dotfiles, the end4-pC shell, the `yay-bin` build recipe, and the checksum
  of BlackArch's setup script.
- The desktop's own packages (Quickshell and others) come prebuilt on the installer ISO, built
  from the pinned dotfiles and checked against a checksum list. An ISO built without them
  compiles the desktop during the install; those AUR recipes are then *not* pinned.
- The AUR (`yay`) is unreviewed community software. Read a PKGBUILD before installing it.
- The end4-pC shell's "Update dots" button replaces the shell with the newest upstream version
  and removes the privacy patches in section 9.

## 4. Firewall

`nftables`, rules in `/etc/nftables.conf`: incoming connections are dropped unless this computer
started them; outgoing connections are not restricted. To open a port, add for example
`tcp dport 22 accept` to the `input` chain, then `sudo systemctl reload nftables`.

Bluetooth is installed, but the radio stays off until you switch it on
(`AutoEnable=false` in `/etc/bluetooth/main.conf`).

## 5. App confinement

- **AppArmor** is on. Arch ships profiles for only a few programs, so on its own this confines
  little; it is the base other tools build on.
- **Flatpak** with Flathub is set up. Apps installed from it (`flatpak install flathub <app>`)
  run in a sandbox. Prefer it for browsers, chat apps and anything that opens untrusted files.

## 6. Kernel hardening

- `/etc/sysctl.d/90-ulmaria-hardening.conf`: kernel pointers and logs hidden from users,
  restricted `ptrace`, no unprivileged eBPF, no `kexec`, no memory dumps of crashed programs,
  stricter network defaults.
- Kernel command line (`GRUB_CMDLINE_LINUX` in `/etc/default/grub`): memory is zeroed when
  handed out and when freed, and allocation is randomized. This costs a few percent of speed.
- `/etc/modprobe.d/ulmaria-blacklist.conf`: rarely used network protocols and FireWire can't load.
- Not done: the `linux-hardened` kernel. It switches off unprivileged user namespaces, which
  Flatpak and browser sandboxes rely on.

## 7. Input isolation

`ydotool` is installed by the desktop but its daemon is switched off (masked): it lets any
program running as you type and click in every window. Without it the on-screen keyboard does
not work. To switch it on anyway:
`sudo systemctl --global unmask ydotool && systemctl --user enable --now ydotool`.

The `i2c-dev` module is loaded so the desktop can set the brightness of external monitors.

## 8. Network privacy

- `/etc/NetworkManager/conf.d/90-ulmaria-privacy.conf`: a different hardware (MAC) address on
  every network, a random one while scanning, temporary IPv6 addresses, the computer's name is
  not sent to the network, no periodic connectivity check.
- `/etc/systemd/resolved.conf.d/ulmaria-dns.conf`: all DNS lookups go to Quad9 over TLS.
  **Hotel and airport Wi-Fi login pages** often need the network's own DNS. If such a page does
  not open: `sudo resolvectl dnsovertls <interface> no; sudo resolvectl dns <interface> <router address>`
  (until the next restart), or change `DNSOverTLS=yes` to `opportunistic` in that file.
- `tor`, `torsocks` and `wireguard-tools` are installed; none is running. `torsocks <command>`
  after `sudo systemctl start tor` sends one program through Tor.

## 9. Desktop

Switched off by the installer, because they contact outside services without being asked:

| What | Where it went | Changed in |
|---|---|---|
| Public IP lookup at login and on every network change | api.ipify.org | `~/.config/quickshell/end4-pC/services/Network.qml` |
| Lyrics lookup for every song played | lrclib.net and two others | `~/.config/quickshell/end4-pC/services/LyricsService.qml` |
| Location agent (GeoClue) at login | location services | `~/.config/hypr/hyprland/execs.lua` |
| Weather by GPS location | weather service | `bar.weather.enableGPS` in `~/.config/illogical-impulse/config.json` |
| Update counter every 2 hours | Arch mirrors, AUR | `updates.enableCheck` in the same file |

Each change is marked with a comment containing "Ulmaria"; remove the marked line to undo it.

Still on, and worth knowing:

- **Features you start yourself** send what you give them to the service named: AI chat (Gemini,
  Mistral, OpenRouter), web search (Google), image search (uploads the screenshot to uguu.se,
  then Google Lens), the translator, online wallpapers, music recognition (Shazam), the
  anime/booru sidebar. `policies.ai` and `policies.weeb` set to `0` in `config.json` hide the
  AI and booru sidebars.
- **Album covers** are downloaded from the address the music player gives.
- **Clipboard history** keeps everything you copy, passwords included, in `~/.cache/cliphist`.
  Clear it with `cliphist wipe`; switch it off by removing the two `cliphist store` lines in
  `~/.config/hypr/hyprland/execs.lua`.
- The screen locks after 5 minutes without input.

## 10. Updates and recovery

- A daily check (`ulmaria-updates.timer`) notifies you about updates, and separately about
  installed packages with known vulnerabilities (`arch-audit`). Install with `sudo pacman -Syu`.
- **Snapshots.** `snapper` takes a snapshot of the system (not `/home`) before and after every
  pacman transaction and keeps the last 10. `sudo snapper list` shows them;
  `sudo snapper undochange <before>..<after>` reverts the files a transaction changed.
  The kernels in `/boot` are copied to `/.bootbackup` before each kernel update, so a snapshot
  holds the kernels matching it.
- **Second kernel.** `linux-lts` starts by default; `linux` is installed beside it. If an update
  leaves the system unable to start, hold Shift (BIOS) or press Esc (UEFI) at power-on and pick
  the other kernel.
