#!/usr/bin/env bash
# Ulmaria install engine. Erases one disk and installs the system onto it.
#
#   install.sh <settings.env>
#
# The settings file is written by the installer app (shell-quoted, mode 600):
#   DISK HOSTNAME USERNAME FULLNAME PASSWORD LOCALE KEYBOARD TIMEZONE
#   DISTRO_NAME INSTALL_DESKTOP INSTALL_YAY INSTALL_BLACKARCH
#
# Output protocol, read line by line by the app:
#   ::progress <0-100> <message>   overall progress and the current step
#   ::error <message>              fatal error (the script then exits non-zero)
#   anything else                  log output
set -Eeuo pipefail

SETTINGS=${1:?usage: install.sh <settings.env>}
# shellcheck source=/dev/null
source "$SETTINGS"
rm -f "$SETTINGS"   # it holds the password

: "${DISK:?}" "${HOSTNAME:?}" "${USERNAME:?}" "${PASSWORD:?}" "${LOCALE:?}" "${KEYBOARD:?}" "${TIMEZONE:?}"
DISTRO_NAME=${DISTRO_NAME:-Ulmaria}
FULLNAME=${FULLNAME:-}
INSTALL_DESKTOP=${INSTALL_DESKTOP:-1}
INSTALL_YAY=${INSTALL_YAY:-1}
INSTALL_BLACKARCH=${INSTALL_BLACKARCH:-0}

MNT=/mnt/ulmaria-target
INSTALLER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)   # app/, engine/, sddm/ ...
LOG=/tmp/ulmaria-install.log   # copied to /var/log on the new system at the end
exec > >(tee -a "$LOG") 2>&1
ARCH=$(uname -m)
[[ -d /sys/firmware/efi ]] && FIRMWARE=uefi || FIRMWARE=bios
DESKTOP_DOTS=https://github.com/end-4/dots-hyprland.git
DESKTOP_SHELL=https://github.com/pctrade/end4-pC.git

STEP="Starting"
TARGET_CMD=""
progress() { STEP="${*:2}"; echo "::progress $1 ${*:2}"; }
fail() { echo "::error $*"; exit 1; }
# Name the step and the real command: for commands run in the new system $BASH_COMMAND
# is only the arch-chroot wrapper line.
on_error() {
  local cmd=$1
  [[ $cmd == *'arch-chroot "$MNT"'* && -n $TARGET_CMD ]] && cmd=$TARGET_CMD
  fail "Step \"$STEP\" failed: $cmd"
}
trap 'on_error "$BASH_COMMAND"' ERR

# Run a command inside the new system.
in_target() { TARGET_CMD="$*"; arch-chroot "$MNT" "$@"; }
# Run a command inside the new system as the new user.
as_user() { TARGET_CMD="$*"; arch-chroot "$MNT" runuser -u "$USERNAME" -- "$@"; }

cleanup() {
  rm -f "$MNT/etc/sudoers.d/99-installer" 2>/dev/null || true
  swapoff "$MNT/swapfile" 2>/dev/null || true
  umount -R "$MNT" 2>/dev/null || true
}
trap cleanup EXIT

#####################################################################################
progress 1 "Checking the installation environment"

[[ $EUID -eq 0 ]] || fail "The install engine must run as root."
[[ -b $DISK ]] || fail "$DISK is not a disk."
[[ $(lsblk -dno TYPE "$DISK") == disk ]] || fail "$DISK is not a whole disk."
for mounted in / /run/archiso/bootmnt; do
  src=$(findmnt -no SOURCE "$mounted" 2>/dev/null || true)
  [[ -n $src ]] || continue
  [[ "/dev/$(lsblk -no PKNAME "$src" 2>/dev/null | head -1)" == "$DISK" || $src == "$DISK" ]] &&
    fail "$DISK holds the running system; choose another disk."
done
case $ARCH in
  x86_64)  KERNEL=linux-lts;     GRUB_EFI_TARGET=x86_64-efi; UCODE=(intel-ucode amd-ucode) ;;
  aarch64) KERNEL=linux-aarch64; GRUB_EFI_TARGET=arm64-efi;  UCODE=() ;;   # Arch Linux ARM test build
  *) fail "Unsupported CPU architecture: $ARCH" ;;
esac
[[ $FIRMWARE == bios && $ARCH != x86_64 ]] && fail "BIOS boot is only supported on x86_64."

# Online if any service the install uses answers (one site being down shouldn't stop it).
online() {
  local url
  for url in https://geo.mirror.pkgbuild.com http://mirror.archlinuxarm.org https://aur.archlinux.org https://github.com; do
    curl -sS -o /dev/null --max-time 5 "$url" 2>/dev/null && return 0
  done
  return 1
}
for _ in {1..20}; do
  online && break
  sleep 2
done
online || fail "No internet connection. Connect to a network and try again."

timedatectl set-ntp true 2>/dev/null || true

#####################################################################################
progress 4 "Preparing $DISK"

# Release anything still using the disk (mounted partitions, swap).
umount -R "$MNT" 2>/dev/null || true
for part in $(lsblk -lnpo PATH,TYPE "$DISK" | awk '$2=="part"{print $1}'); do
  umount "$part" 2>/dev/null || true
  swapoff "$part" 2>/dev/null || true
done
wipefs -af "$DISK"

# GPT partition type GUIDs
EFI_SYSTEM=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
BIOS_BOOT=21686148-6449-6E6F-744E-656564454649   # the bytes of "Hah!IdontNeedEFI"; GRUB lives here on BIOS PCs
LINUX_FS=0FC63DAF-8483-4772-8E79-3D69D8477DE4

if [[ $FIRMWARE == uefi ]]; then
  # 1 GiB EFI system partition + root
  BOOT_TYPE=$EFI_SYSTEM
  sfdisk --wipe always --wipe-partitions always "$DISK" <<EOF
label: gpt
size=1GiB, type=$EFI_SYSTEM, name="EFI"
type=$LINUX_FS, name="root"
EOF
else
  # 1 MiB BIOS boot partition for GRUB + root
  BOOT_TYPE=$BIOS_BOOT
  sfdisk --wipe always --wipe-partitions always "$DISK" <<EOF
label: gpt
size=1MiB, type=$BIOS_BOOT, name="bios"
type=$LINUX_FS, name="root"
EOF
fi
# Check the types now rather than have GRUB fail on them later.
[[ $(sfdisk --part-type "$DISK" 1) == "$BOOT_TYPE" ]] ||
  fail "Partition 1 on $DISK has type $(sfdisk --part-type "$DISK" 1), expected $BOOT_TYPE."
partprobe "$DISK" 2>/dev/null || true
udevadm settle

mapfile -t PARTS < <(lsblk -lnpo PATH,TYPE "$DISK" | awk '$2=="part"{print $1}')
[[ ${#PARTS[@]} -eq 2 ]] || fail "Expected 2 partitions on $DISK, found ${#PARTS[@]}."
BOOT_PART=${PARTS[0]}
ROOT_PART=${PARTS[1]}

progress 7 "Formatting partitions"
mkfs.ext4 -F -L root "$ROOT_PART"
mkdir -p "$MNT"
mount "$ROOT_PART" "$MNT"
if [[ $FIRMWARE == uefi ]]; then
  mkfs.fat -F 32 -n EFI "$BOOT_PART"
  mount --mkdir "$BOOT_PART" "$MNT/efi"
fi

#####################################################################################
progress 10 "Installing the base system"

PACKAGES=(
  base "$KERNEL" linux-firmware mkinitcpio "${UCODE[@]}"
  grub sudo networkmanager git base-devel nano vim man-db
  pipewire pipewire-pulse wireplumber rtkit bluez bluez-utils
  xdg-user-dirs
)
[[ $FIRMWARE == uefi ]] && PACKAGES+=(efibootmgr)
[[ $INSTALL_DESKTOP == 1 ]] && PACKAGES+=(hyprland sddm kitty dbus)

# pacstrap prints one line per package; turn its "(n/total)" counters into progress 10-35.
# It copies the live system's keyring, which also works on Arch Linux ARM.
# Mirrors sometimes stall; a retry reuses the packages already downloaded.
for attempt in 1 2 3; do
  # Without a terminal pacman prints "Packages (N) ...", one "<pkg> downloading..." line per
  # download, then "(i/N) installing <pkg>": downloads move 10-20%, installing 20-35%.
  if pacstrap "$MNT" "${PACKAGES[@]}" 2>&1 | {
    total=0 got=0
    while IFS= read -r line; do
      echo "$line"
      if [[ $line =~ ^Packages\ \(([0-9]+)\) ]]; then
        total=${BASH_REMATCH[1]}
      elif [[ $line == *" downloading..." && $total -gt 0 ]]; then
        got=$((got + 1))
        progress $((10 + 10 * (got < total ? got : total) / total)) "Downloading packages ($got of $total)"
      elif [[ $line =~ ^\(\ *([0-9]+)/([0-9]+)\)\ installing ]]; then
        progress $((20 + 15 * BASH_REMATCH[1] / BASH_REMATCH[2])) "Installing the base system"
      fi
    done
  }; then
    break
  fi
  [[ $attempt -eq 3 ]] && fail "Installing the base system failed. Check the internet connection and see the log."
  progress 10 "Download interrupted, retrying ($attempt of 3)"
  sleep 5
done

#####################################################################################
progress 36 "Configuring the system"

genfstab -U "$MNT" >> "$MNT/etc/fstab"

# PCs with little RAM: add a 4 GB swap file. Compiling the desktop (Quickshell) can need more
# memory than ~4 GB PCs have, and it helps everyday use too. Used right away for the install.
mem_kb=$(awk '/^MemTotal/{print $2}' /proc/meminfo)
if (( mem_kb < 6 * 1024 * 1024 )); then
  progress 37 "Adding swap space"
  fallocate -l 4G "$MNT/swapfile"
  chmod 600 "$MNT/swapfile"
  mkswap "$MNT/swapfile"
  swapon "$MNT/swapfile"
  echo "/swapfile none swap defaults 0 0" >> "$MNT/etc/fstab"
fi

ln -sf "/usr/share/zoneinfo/$TIMEZONE" "$MNT/etc/localtime"
in_target hwclock --systohc || true

# Generate the chosen locale, plus en_US as a fallback.
sed -i "s/^#\(${LOCALE//./\\.} \)/\1/; s/^#\(en_US\.UTF-8 \)/\1/" "$MNT/etc/locale.gen"
in_target locale-gen
echo "LANG=$LOCALE" > "$MNT/etc/locale.conf"

# Console keymap if one exists with the same name as the keyboard layout, else US.
if find "$MNT/usr/share/kbd/keymaps" -name "$KEYBOARD.map.gz" | grep -q .; then
  echo "KEYMAP=$KEYBOARD" > "$MNT/etc/vconsole.conf"
else
  echo "KEYMAP=us" > "$MNT/etc/vconsole.conf"
fi
mkdir -p "$MNT/etc/X11/xorg.conf.d"
cat > "$MNT/etc/X11/xorg.conf.d/00-keyboard.conf" <<EOF
Section "InputClass"
    Identifier "system-keyboard"
    MatchIsKeyboard "on"
    Option "XkbLayout" "$KEYBOARD"
EndSection
EOF

echo "$HOSTNAME" > "$MNT/etc/hostname"
cat > "$MNT/etc/hosts" <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME.localdomain $HOSTNAME
EOF

cat > "$MNT/etc/os-release" <<EOF
NAME="$DISTRO_NAME"
PRETTY_NAME="$DISTRO_NAME"
ID=ulmaria
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;173;198;255"
HOME_URL="https://archlinux.org/"
LOGO=archlinux-logo
EOF

progress 40 "Creating your account"
in_target useradd -m -G wheel -s /bin/bash -c "$FULLNAME" "$USERNAME"
printf '%s:%s\n' "$USERNAME" "$PASSWORD" | in_target chpasswd
in_target passwd -l root   # no root login; the user administers with sudo
echo '%wheel ALL=(ALL:ALL) ALL' > "$MNT/etc/sudoers.d/10-wheel"
chmod 440 "$MNT/etc/sudoers.d/10-wheel"

in_target systemctl enable NetworkManager bluetooth

progress 43 "Building the boot image"
in_target mkinitcpio -P

#####################################################################################
progress 46 "Installing the GRUB bootloader"

sed -i \
  -e 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=0/' \
  -e 's/^#\?GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=hidden/' \
  -e "s/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR=\"$DISTRO_NAME\"/" \
  "$MNT/etc/default/grub"
# Point the kernel at the root filesystem by UUID. grub-mkconfig in a chroot sometimes writes
# the device name instead (e.g. /dev/vdb2), which changes once this is the only disk.
ROOT_UUID=$(blkid -s UUID -o value "$ROOT_PART")
sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"root=UUID=$ROOT_UUID\"|" "$MNT/etc/default/grub"
# GRUB doesn't pair Arch Linux ARM's kernel (/boot/Image) with its initramfs, so name it.
if [[ $ARCH == aarch64 ]]; then
  echo 'GRUB_EARLY_INITRD_LINUX_CUSTOM="initramfs-linux.img"' >> "$MNT/etc/default/grub"
fi

if [[ $FIRMWARE == uefi ]]; then
  # A normal boot entry, plus the fallback path so the disk boots even without one.
  in_target grub-install --target="$GRUB_EFI_TARGET" --efi-directory=/efi --bootloader-id="$DISTRO_NAME" || true
  in_target grub-install --target="$GRUB_EFI_TARGET" --efi-directory=/efi --removable
else
  in_target grub-install --target=i386-pc "$DISK"
fi
in_target grub-mkconfig -o /boot/grub/grub.cfg

#####################################################################################
# The AUR helper and the desktop build packages as the new user, which needs sudo
# without a password prompt. This file is removed when the script exits.
# "!authenticate" also covers `sudo -v` (yay's --sudoloop), which NOPASSWD alone does not while
# the wheel rule still asks for a password; without it yay retries `sudo -v` forever.
printf '%s\n' "$USERNAME ALL=(ALL:ALL) NOPASSWD: ALL" "Defaults:$USERNAME !authenticate" \
  > "$MNT/etc/sudoers.d/99-installer"
chmod 440 "$MNT/etc/sudoers.d/99-installer"

if [[ $INSTALL_YAY == 1 || $INSTALL_DESKTOP == 1 ]]; then
  progress 50 "Installing the yay AUR helper"
  as_user bash -c '
    set -e
    rm -rf /tmp/yay-bin
    git clone --depth 1 https://aur.archlinux.org/yay-bin.git /tmp/yay-bin
    cd /tmp/yay-bin
    makepkg -si --noconfirm
    rm -rf /tmp/yay-bin'
fi

if [[ $INSTALL_BLACKARCH == 1 ]]; then
  progress 53 "Adding the BlackArch repository"
  curl -fsSL -o "$MNT/root/strap.sh" https://blackarch.org/strap.sh
  in_target bash /root/strap.sh
  rm -f "$MNT/root/strap.sh"
fi

#####################################################################################
if [[ $INSTALL_DESKTOP == 1 ]]; then
  progress 55 "Downloading the desktop"
  DOTS_DIR=/home/$USERNAME/.local/share/dots-hyprland
  # ISOs built by the workflow carry the desktop's packages prebuilt (no compiling here),
  # made from a known illogical-impulse commit: use the dotfiles from that same commit.
  PREBUILT=$INSTALLER_DIR/desktop-packages
  SETUP_FLAGS="-f -s --skip-backup --skip-plasmaintg"
  if [[ -f $PREBUILT/DOTS_COMMIT ]]; then
    DOTS_COMMIT=$(<"$PREBUILT/DOTS_COMMIT")
    as_user bash -c "git init -q '$DOTS_DIR' && cd '$DOTS_DIR' && git remote add origin '$DESKTOP_DOTS' &&
                     git fetch -q --depth 1 origin '$DOTS_COMMIT' && git checkout -q -B main FETCH_HEAD"
  else
    as_user git clone --depth 1 "$DESKTOP_DOTS" "$DOTS_DIR"
  fi

  if [[ -f $PREBUILT/DOTS_COMMIT ]]; then
    progress 57 "Installing the desktop"
    mkdir -p "$MNT/var/cache/ulmaria-desktop"
    cp "$PREBUILT"/*.pkg.tar.zst "$MNT/var/cache/ulmaria-desktop/"
    installed=0
    for attempt in 1 2; do
      in_target pacman -Syu --noconfirm || true
      if in_target bash -c 'pacman -U --noconfirm --needed /var/cache/ulmaria-desktop/*.pkg.tar.zst'; then
        installed=1
        break
      fi
    done
    rm -rf "$MNT/var/cache/ulmaria-desktop"
    if [[ $installed == 1 ]]; then
      SETUP_FLAGS+=" --skip-alldeps"   # everything it would build is installed already
      progress 80 "Setting up the desktop"
    else
      echo "Prebuilt desktop packages did not install; building them instead."
    fi
  fi

  # illogical-impulse's own installer. In -f mode a failed command asks
  # "Repeat/Exit/Ignore" on stdin, so feed it "e" to exit instead of looping.
  # dbus-run-session gives it the session bus its gsettings calls need.
  [[ $SETUP_FLAGS == *--skip-alldeps* ]] || progress 57 "Installing the desktop (this is the longest step)"
  total=$(find "$MNT$DOTS_DIR/sdata/dist-arch" -maxdepth 1 -name 'illogical-impulse-*' -type d | wc -l)
  # The package lists from pacstrap go stale while the desktop builds (a mirror replaces a
  # package and the old file 404s), so refresh them first, and retry once on failure:
  # the illogical-impulse setup is safe to re-run.
  for attempt in 1 2; do
    in_target pacman -Syu --noconfirm || true
    if as_user bash -c "cd '$DOTS_DIR' && yes e | dbus-run-session -- ./setup install $SETUP_FLAGS" 2>&1 | {
      # Each package group is named twice in the output ("Next command" and "finished"),
      # so count each name once: progress 57-90%.
      declare -A seen=()
      while IFS= read -r line; do
        echo "$line"
        if [[ $line =~ install-local-pkgbuild\ \./sdata/dist-arch/(illogical-impulse-[a-z0-9-]+) && -z ${seen[${BASH_REMATCH[1]}]:-} ]]; then
          seen[${BASH_REMATCH[1]}]=1
          n=${#seen[@]}
          ((n > total)) && n=$total
          progress $((57 + 33 * n / (total > 0 ? total : 1))) "Installing the desktop ($n of $total)"
        fi
      done
    }; then
      break
    fi
    [[ $attempt -eq 2 ]] && fail "The desktop installer failed. See the log for details."
    echo "Desktop install failed; refreshing package lists and retrying."
  done

  # Its systemd steps are skipped in a chroot (no running systemd), so do them here.
  # ydotool for this user only: enabling it globally also starts it in the login screen's
  # session, where it fails (no access to /dev/uinput).
  as_user mkdir -p "/home/$USERNAME/.config/systemd/user/default.target.wants"
  as_user ln -sf /usr/lib/systemd/user/ydotool.service \
    "/home/$USERNAME/.config/systemd/user/default.target.wants/ydotool.service"
  echo i2c-dev > "$MNT/etc/modules-load.d/i2c-dev.conf"

  # illogical-impulse sets decoration.shadow.render_power = 10, but Hyprland only accepts 1-4,
  # which shows a "Your config has errors" banner on every login. Clamp it to 4.
  sed -i 's/render_power = 10\b/render_power = 4/' "$MNT/home/$USERNAME/.config/hypr/hyprland/general.lua" || true
  in_target systemctl enable sddm

  # The Ulmaria login screen (an SDDM theme matching the installer and end4-pC),
  # with illogical-impulse's cursor.
  mkdir -p "$MNT/usr/share/sddm/themes" "$MNT/etc/sddm.conf.d"
  rm -rf "$MNT/usr/share/sddm/themes/ulmaria"
  cp -r "$INSTALLER_DIR/sddm/ulmaria" "$MNT/usr/share/sddm/themes/ulmaria"
  cat > "$MNT/etc/sddm.conf.d/10-ulmaria.conf" <<'EOF'
[Theme]
Current=ulmaria
CursorTheme=Bibata-Modern-Classic
CursorSize=24
EOF

  progress 91 "Installing the end4-pC shell"
  as_user mkdir -p "/home/$USERNAME/.config/quickshell"
  as_user git clone --depth 1 "$DESKTOP_SHELL" "/home/$USERNAME/.config/quickshell/end4-pC"

  HYPR_CUSTOM=/home/$USERNAME/.config/hypr/custom
  as_user mkdir -p "$HYPR_CUSTOM"
  as_user bash -c "cat >> '$HYPR_CUSTOM/variables.lua'" <<'EOF'

-- Added by the Ulmaria installer: use the end4-pC shell
hl.env("qsConfig", "end4-pC")
EOF
  as_user bash -c "cat >> '$HYPR_CUSTOM/general.lua'" <<EOF

-- Added by the Ulmaria installer: keyboard layout
hl.config({ input = { kb_layout = "$KEYBOARD" } })

-- Added by the Ulmaria installer: draw the pointer in software. With hardware cursors,
-- older graphics chips hide the pointer until the mouse moves.
hl.config({ cursor = { no_hardware_cursors = 1 } })
EOF
  as_user bash -c "cat >> '$HYPR_CUSTOM/keybinds.lua'" <<'EOF'

-- Added by the Ulmaria installer: open end4-pC settings
hl.bind("SUPER + escape", hl.dsp.global("quickshell:settingsToggle"), {description = "Toggle settings"})
EOF
fi

#####################################################################################
progress 96 "Finishing up"
in_target xdg-user-dirs-update 2>/dev/null || true
rm -f "$MNT/etc/sudoers.d/99-installer"
progress 100 "Done"
# The password never appears in the log: it is only passed to chpasswd on stdin.
install -Dm600 "$LOG" "$MNT/var/log/ulmaria-install.log"
sync
