#!/usr/bin/env bash
# Build the x86_64 installer ISO with archiso. Run as root on an x86_64 Arch Linux
# machine (or a privileged archlinux container):
#
#   sudo pacman -S --needed archiso
#   sudo ./build-iso.sh            -> out/ulmaria-YYYY.MM.DD-x86_64.iso
#
# Starts from Arch's official "releng" profile (the profile of the Arch install ISO,
# which boots on both BIOS and UEFI) and adds the Hyprland live session and the installer.
set -euo pipefail
cd "$(dirname "$0")"
INSTALLER=$(cd .. && pwd)
WORK=${WORK:-/tmp/ulmaria-archiso-work}
PROFILE=$WORK/profile

[[ $EUID -eq 0 ]] || { echo "Run as root."; exit 1; }
[[ $(uname -m) == x86_64 ]] || { echo "Build this on x86_64."; exit 1; }
command -v mkarchiso >/dev/null || { echo "Install archiso: pacman -S archiso"; exit 1; }

rm -rf "$WORK"
mkdir -p "$WORK"
cp -r /usr/share/archiso/configs/releng "$PROFILE"
AIROOT=$PROFILE/airootfs

# ---------------------------------------------------------------- packages
cat >> "$PROFILE/packages.x86_64" <<'EOF'
# Ulmaria live session
hyprland
kitty
mesa
vulkan-intel
vulkan-radeon
python
pyside6
qt6-declarative
qt6-wayland
qt6-svg
git
sudo
ttf-dejavu
EOF

# Never unpack what the live session does not use: man pages, Hyprland's default wallpapers
# (the session shows a plain colour), and firmware for NVIDIA and AMD graphics cards (the
# installer's pages also draw without it, more slowly; Wi-Fi firmware stays). Skipping them
# here means they are neither installed nor compressed.
sed -i '/^\[options\]/a NoExtract = usr/share/man/* usr/share/hypr/wall*.png usr/lib/firmware/nvidia/* usr/lib/firmware/amdgpu/* usr/lib/firmware/radeon/* usr/include/* usr/lib/*.a usr/share/doc/* usr/share/gtk-doc/* usr/share/info/* usr/share/gir-1.0/* usr/share/locale/* !usr/share/locale/en* !usr/share/locale/locale.alias' \
  "$PROFILE/pacman.conf"
grep -q '^NoExtract = usr/share/man' "$PROFILE/pacman.conf"

# Tools of Arch's install ISO that the installer never calls. Each line that is not in the
# list (the list changes between archiso versions) is simply not found.
for package in archinstall clonezilla partimage fsarchiver ddrescue testdisk nmap tcpdump lynx \
  irssi tmux screen vim espeakup brltty livecd-sounds darkhttpd gpm lftp mc man-db man-pages \
  texinfo cloud-init qemu-guest-agent virtualbox-guest-utils-nox hyperv open-vm-tools open-iscsi \
  openconnect openvpn pptpclient ppp rp-pppoe vpnc xl2tpd modemmanager \
  usb_modeswitch mmc-utils tpm2-tools udftools xfsprogs jfsutils f2fs-tools bcachefs-tools \
  nilfs-utils mdadm dmraid sof-firmware alsa-utils bind ldns sequoia-sq openpgp-card-tools \
  pcsclite libfido2 kitty-terminfo foot-terminfo rxvt-unicode-terminfo wezterm-terminfo \
  wvdial; do
  sed -i "/^${package}\$/d" "$PROFILE/packages.x86_64"
done

# Compress with zstd instead of xz: the build is many times faster and the live system reads
# faster, for an image a little larger. (xz spent 25 minutes here; a third of the image is
# firmware and kernel modules that are already compressed and cannot shrink.)
sed -i "s/^airootfs_image_tool_options=.*/airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '10' '-b' '1M')/" \
  "$PROFILE/profiledef.sh"
grep -q "^airootfs_image_tool_options=('-comp' 'zstd'" "$PROFILE/profiledef.sh"
# The same for the live system's boot image.
if [[ -f $AIROOT/etc/mkinitcpio.conf.d/archiso.conf ]]; then
  sed -i -e 's/^COMPRESSION=.*/COMPRESSION="zstd"/' -e 's/^COMPRESSION_OPTIONS=.*/COMPRESSION_OPTIONS=(-10 -T0)/' \
    "$AIROOT/etc/mkinitcpio.conf.d/archiso.conf"
  grep -H COMPRESSION "$AIROOT/etc/mkinitcpio.conf.d/archiso.conf"
fi

# ---------------------------------------------------------------- identity
sed -i \
  -e 's/^iso_name=.*/iso_name="ulmaria"/' \
  -e 's/^iso_label=.*/iso_label="ULMARIA_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"/' \
  -e 's/^iso_publisher=.*/iso_publisher="Ulmaria"/' \
  -e 's/^iso_application=.*/iso_application="Ulmaria installer"/' \
  "$PROFILE/profiledef.sh"
echo ulmaria-live > "$AIROOT/etc/hostname"

# ---------------------------------------------------------------- live user
# uid 1000, no password, passwordless sudo (the installer needs root)
echo 'live:x:1000:1000::/home/live:/bin/bash' >> "$AIROOT/etc/passwd"
echo 'live::14871::::::' >> "$AIROOT/etc/shadow"
echo 'live:x:1000:' >> "$AIROOT/etc/group"
echo 'live:!*::' >> "$AIROOT/etc/gshadow"
# sudo access comes from sudoers.d/live; screen and input access from the logind session.
install -Dm440 /dev/stdin "$AIROOT/etc/sudoers.d/live" <<< 'live ALL=(ALL:ALL) NOPASSWD: ALL'

# log in as "live" on the screen instead of root
mkdir -p "$AIROOT/etc/systemd/system/getty@tty1.service.d"
cat > "$AIROOT/etc/systemd/system/getty@tty1.service.d/autologin.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\u' --noclear --autologin live %I $TERM
EOF

install -Dm644 "$INSTALLER/live/hyprland.lua" "$AIROOT/home/live/.config/hypr/hyprland.lua"
install -Dm644 "$INSTALLER/live/bash_profile" "$AIROOT/home/live/.bash_profile"

# ---------------------------------------------------------------- installer
mkdir -p "$AIROOT/opt/ulmaria-installer"
cp -r "$INSTALLER/app" "$INSTALLER/engine" "$INSTALLER/live" "$INSTALLER/sddm" "$INSTALLER/system" \
  "$INSTALLER/pins.env" "$INSTALLER/pins-agents.env" "$AIROOT/opt/ulmaria-installer/"
find "$AIROOT/opt/ulmaria-installer" -name __pycache__ -prune -exec rm -rf {} +
# Prebuilt desktop packages (build-desktop-packages.sh), so installs don't compile anything.
if [[ -f desktop-packages/DOTS_COMMIT ]]; then
  (cd desktop-packages && sha256sum -c --quiet SHA256SUMS)
  cp -r desktop-packages "$AIROOT/opt/ulmaria-installer/desktop-packages"
  echo "Including $(ls desktop-packages/*.pkg.tar.zst | wc -l) prebuilt desktop packages"
else
  echo "No prebuilt desktop packages: installs from this ISO will compile the desktop"
fi
install -Dm755 "$INSTALLER/live/ulmaria-installer" "$AIROOT/usr/local/bin/ulmaria-installer"

# ownership and modes inside the image
python3 - "$PROFILE/profiledef.sh" <<'EOF'
import sys
path = sys.argv[1]
text = open(path).read()
extra = '''  ["/etc/sudoers.d/live"]="0:0:440"
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/home/live"]="1000:1000:750"
  ["/home/live/.bash_profile"]="1000:1000:644"
  ["/home/live/.config"]="1000:1000:755"
  ["/home/live/.config/hypr"]="1000:1000:755"
  ["/home/live/.config/hypr/hyprland.lua"]="1000:1000:644"
  ["/usr/local/bin/ulmaria-installer"]="0:0:755"
  ["/opt/ulmaria-installer/engine/install.sh"]="0:0:755"
'''
text = text.replace("file_permissions=(\n", "file_permissions=(\n" + extra, 1)
open(path, "w").write(text)
EOF

mkdir -p out
# Keep the live system on the USB instead of copying it into RAM, so PCs with little memory
# have it free for the install (the USB stays plugged in until the install is done).
grep -rl 'archisobasedir=' "$PROFILE"/{efiboot,grub,syslinux} 2>/dev/null |
  xargs -r sed -i '/archisobasedir=/ s/$/ copytoram=n/'
grep -rh 'copytoram=n' "$PROFILE"/{efiboot,grub,syslinux} 2>/dev/null | head -3

mkarchiso -v -w "$WORK/build" -o out "$PROFILE"
ls -lh out/
