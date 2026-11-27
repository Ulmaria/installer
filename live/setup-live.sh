#!/usr/bin/env bash
# Turns an Arch Linux ARM root filesystem into the live installer system (ARM test build).
# Runs inside a chroot of that filesystem; the installer files are in /opt/ulmaria-installer.
set -euxo pipefail
SRC=/opt/ulmaria-installer

# pacman's download sandbox needs kernel features the build VM may not have.
PACMAN=(pacman --noconfirm --disable-sandbox)

# Several mirrors and fewer parallel downloads (also used by the installer's pacstrap), plus retries below.
bash "$SRC/live/configure-pacman.sh"

pacman-key --init
pacman-key --populate archlinuxarm
for attempt in 1 2 3 4 5; do
  "${PACMAN[@]}" -Syu --needed \
    hyprland kitty mesa python pyside6 qt6-declarative qt6-wayland qt6-svg \
    arch-install-scripts dosfstools e2fsprogs btrfs-progs cryptsetup rsync util-linux grub efibootmgr \
    curl git sudo ttf-dejavu && break
  [[ $attempt -eq 5 ]] && exit 1
  echo "download failed, retrying ($attempt)"; sleep 10
done
"${PACMAN[@]}" -Scc >/dev/null || true

cat > /etc/fstab <<'EOF'
LABEL=LIVE_ROOT  /          ext4  defaults  0 1
LABEL=LIVE_EFI   /boot/efi  vfat  defaults  0 2
EOF
echo ulmaria-live > /etc/hostname
sed -i 's/^#\(en_US\.UTF-8 \)/\1/' /etc/locale.gen
locale-gen
echo LANG=en_US.UTF-8 > /etc/locale.conf

# Accounts: "live" runs the session and may use sudo without a password (the installer needs root).
# root/root is for the serial console of this test VM only.
userdel -r alarm 2>/dev/null || true
id live >/dev/null 2>&1 || useradd -m -G wheel,video,input -s /bin/bash live
passwd -d live
echo 'live ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/live
chmod 440 /etc/sudoers.d/live
echo root:root | chpasswd

# Log in automatically: "live" on the screen (starts Hyprland), root on the serial console.
mkdir -p /etc/systemd/system/getty@tty1.service.d /etc/systemd/system/serial-getty@ttyAMA0.service.d
cat > /etc/systemd/system/getty@tty1.service.d/autologin.conf <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\u' --noclear --autologin live %I $TERM
EOF
cat > /etc/systemd/system/serial-getty@ttyAMA0.service.d/autologin.conf <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\u' --keep-baud --autologin root 115200,57600,38400,9600 %I $TERM
EOF

install -Dm644 "$SRC/live/hyprland.lua" /home/live/.config/hypr/hyprland.lua
install -Dm644 "$SRC/live/bash_profile" /home/live/.bash_profile
chown -R live:live /home/live
install -Dm755 "$SRC/live/ulmaria-installer" /usr/local/bin/ulmaria-installer
chmod 755 "$SRC/engine/install.sh"

# Built from another kernel, so don't let mkinitcpio guess which drivers are needed.
sed -i 's/ autodetect / /' /etc/mkinitcpio.conf
mkinitcpio -P

# GRUB doesn't pair Arch Linux ARM's kernel (/boot/Image) with its initramfs, so name it.
# The build VM can't resolve UUIDs, so point at the root filesystem by label.
sed -i \
  -e 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=0/' \
  -e 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="root=LABEL=LIVE_ROOT console=ttyAMA0 console=tty1"/' \
  /etc/default/grub
grep -q '^GRUB_EARLY_INITRD_LINUX_CUSTOM' /etc/default/grub ||
  echo 'GRUB_EARLY_INITRD_LINUX_CUSTOM="initramfs-linux.img"' >> /etc/default/grub
grub-install --target=arm64-efi --efi-directory=/boot/efi --removable --no-nvram
grub-mkconfig -o /boot/grub/grub.cfg

ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
echo "live system ready"
