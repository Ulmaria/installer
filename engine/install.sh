#!/usr/bin/env bash
# Ulmaria install engine. Erases one disk and installs the system onto it.
#
#   install.sh <settings.env>
#
# The settings file is written by the installer app (shell-quoted, mode 600):
#   DISK HOSTNAME USERNAME FULLNAME PASSWORD LOCALE KEYBOARD TIMEZONE
#   DISTRO_NAME INSTALL_DESKTOP INSTALL_YAY INSTALL_BLACKARCH
#   ENCRYPT            1 (default) encrypts the disk with LUKS2
#   DISK_PASSPHRASE    unlocks the disk at boot (default: PASSWORD)
#   EXTRA_KERNEL_PARAMS  added to the kernel command line (the tests use a serial console)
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
# 1: opencode, Cline and Bun rebuilt for processors without SSE4.2 (Core 2, Pentium Dual-Core,
# Athlon 64...), on which the official builds stop with "Illegal instruction".
INSTALL_LEGACY_AGENTS=${INSTALL_LEGACY_AGENTS:-0}
ENCRYPT=${ENCRYPT:-1}
FAST_MODE=${FAST_MODE:-0}   # 1: no desktop effects, no memory wipe on free (for slow PCs)
DISK_PASSPHRASE=${DISK_PASSPHRASE:-$PASSWORD}
EXTRA_KERNEL_PARAMS=${EXTRA_KERNEL_PARAMS:-}

MNT=/mnt/ulmaria-target
CRYPT_NAME=cryptroot   # the unlocked disk appears as /dev/mapper/cryptroot
INSTALLER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)   # app/, engine/, sddm/ ...
LOG=/tmp/ulmaria-install.log   # copied to /var/log on the new system at the end
exec > >(tee -a "$LOG") 2>&1
ARCH=$(uname -m)
[[ -d /sys/firmware/efi ]] && FIRMWARE=uefi || FIRMWARE=bios
DESKTOP_DOTS=https://github.com/end-4/dots-hyprland.git
DESKTOP_SHELL=https://github.com/pctrade/end4-pC.git

# The exact versions of everything fetched from outside Arch's signed repositories.
# shellcheck source=../pins.env
source "$INSTALLER_DIR/pins.env"
# shellcheck source=../pins-agents.env
source "$INSTALLER_DIR/pins-agents.env"
: "${DOTS_COMMIT:?}" "${SHELL_COMMIT:?}" "${YAY_BIN_COMMIT:?}" "${BLACKARCH_STRAP_SHA256:?}"
: "${LEGACY_BUN_TAG:?}" "${LEGACY_BUN_SHA256:?}" "${LEGACY_OPENCODE_TAG:?}" "${LEGACY_OPENCODE_SHA256:?}"
: "${LEGACY_CLINE_TAG:?}" "${LEGACY_CLINE_SHA256:?}"

STEP="Starting"
TARGET_CMD=""
PROGRESS_STATE=/tmp/ulmaria-progress   # the current percentage and step, for download_monitor
DOWNLOAD_STATE=/tmp/ulmaria-download   # "<total KiB> <cache size at start, KiB>" while pacstrap downloads
rm -f "$PROGRESS_STATE" "$DOWNLOAD_STATE"
progress() {
  STEP="${*:2}"
  printf '%s\n%s\n' "$1" "$STEP" > "$PROGRESS_STATE"
  echo "::progress $1 $STEP"
}
# Without a terminal pacman reports no download sizes or speeds, so watch the new system's
# package cache grow instead. Runs in the background for the whole install: while packages
# are being downloaded, the status line shows how much and how fast.
download_monitor() {
  set +e; trap - ERR
  local cache=$MNT/var/cache/pacman/pkg last="" now pct step total base got rate speed shown=0
  while sleep 2; do
    now=$(du -sk "$cache" 2>/dev/null | cut -f1)
    [[ -n $now ]] || continue
    if [[ -n $last ]] && (( now - last >= 100 )); then
      { read -r pct; read -r step; } < "$PROGRESS_STATE" 2>/dev/null || { last=$now; continue; }
      rate=$(( (now - last) / 2 ))
      speed="$(( rate / 1024 )).$(( rate % 1024 * 10 / 1024 )) MB/s"
      total=0 base=0
      [[ -r $DOWNLOAD_STATE ]] && read -r total base < "$DOWNLOAD_STATE"
      if (( total > 0 )); then
        got=$(( now - base )); (( got > total )) && got=$total; (( got < 0 )) && got=0
        echo "::progress $(( 10 + 10 * got / total )) Downloading packages: $(( got / 1024 )) of $(( total / 1024 )) MB, $speed"
      else
        echo "::progress $pct $step (downloading, $speed)"
      fi
      shown=1
    elif (( shown )) && [[ ! -r $DOWNLOAD_STATE ]]; then
      { read -r pct; read -r step; } < "$PROGRESS_STATE" 2>/dev/null && echo "::progress $pct $step"
      shown=0
    fi
    last=$now
  done
}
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
# Fetch exactly one commit of a repository, as the new user.
# True if every graphics card here is one whose driver handles hardware cursors well: AMD, the
# NVIDIA proprietary driver, and Intel from about 2013 on (told apart by the CPU having AVX2).
modern_graphics() {
  local card driver found=0
  for card in /sys/class/drm/card[0-9]; do
    [[ -e $card/device/driver ]] || continue
    driver=$(basename "$(readlink "$card/device/driver")")
    found=1
    case $driver in
      amdgpu|nvidia|xe) ;;
      i915) grep -qw avx2 /proc/cpuinfo || return 1 ;;
      *) return 1 ;;
    esac
  done
  [[ $found == 1 ]]
}
fetch_commit() {   # <url> <commit> <directory in the new system>
  as_user bash -c "set -e; rm -rf '$3'; git init -q '$3'; cd '$3'; git remote add origin '$1'
                   git fetch -q --depth 1 origin '$2'; git checkout -q -B main FETCH_HEAD
                   [[ \$(git rev-parse HEAD) == '$2' ]]"
}
# Enable services that are installed (some packages are optional on the ARM test build).
enable_services() {
  local unit
  for unit in "$@"; do
    if [[ -e $MNT/usr/lib/systemd/system/$unit ]]; then
      in_target systemctl enable "$unit"
    else
      echo "Not installed, not enabled: $unit"
    fi
  done
}

cleanup() {
  [[ -n ${MONITOR_PID:-} ]] && kill "$MONITOR_PID" 2>/dev/null
  rm -f "$MNT/etc/sudoers.d/99-installer" 2>/dev/null || true
  swapoff "$MNT/swap/swapfile" 2>/dev/null || true
  umount -R "$MNT" 2>/dev/null || true
  cryptsetup close "$CRYPT_NAME" 2>/dev/null || true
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
  x86_64)  KERNELS=(linux-lts linux);  GRUB_EFI_TARGET=x86_64-efi; UCODE=(intel-ucode amd-ucode) ;;
  aarch64) KERNELS=(linux-aarch64);    GRUB_EFI_TARGET=arm64-efi;  UCODE=() ;;   # Arch Linux ARM test build
  *) fail "Unsupported CPU architecture: $ARCH" ;;
esac
[[ $FIRMWARE == bios && $ARCH != x86_64 ]] && fail "BIOS boot is only supported on x86_64."
# Secure Boot signing: UEFI PCs only.
[[ $FIRMWARE == uefi && $ARCH == x86_64 ]] && SIGN_BOOT=1 || SIGN_BOOT=0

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

# Release anything still using the disk (mounted partitions, swap, an earlier attempt).
umount -R "$MNT" 2>/dev/null || true
cryptsetup close "$CRYPT_NAME" 2>/dev/null || true
for part in $(lsblk -lnpo PATH,TYPE "$DISK" | awk '$2=="part"{print $1}'); do
  umount "$part" 2>/dev/null || true
  swapoff "$part" 2>/dev/null || true
done
wipefs -af "$DISK"

# GPT partition type GUIDs
EFI_SYSTEM=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
BIOS_BOOT=21686148-6449-6E6F-744E-656564454649   # the bytes of "Hah!IdontNeedEFI"; GRUB lives here on BIOS PCs
LINUX_FS=0FC63DAF-8483-4772-8E79-3D69D8477DE4

# /boot is its own 1 GiB partition, holding GRUB, the kernels and their boot images. It stays
# unencrypted so GRUB needs no disk password of its own; everything else can be encrypted.
if [[ $FIRMWARE == uefi ]]; then
  # The EFI system partition is /boot.
  FIRST_TYPE=$EFI_SYSTEM
  sfdisk --wipe always --wipe-partitions always "$DISK" <<EOF
label: gpt
size=1GiB, type=$EFI_SYSTEM, name="boot"
type=$LINUX_FS, name="root"
EOF
else
  # 1 MiB BIOS boot partition for GRUB, then /boot.
  FIRST_TYPE=$BIOS_BOOT
  sfdisk --wipe always --wipe-partitions always "$DISK" <<EOF
label: gpt
size=1MiB, type=$BIOS_BOOT, name="bios"
size=1GiB, type=$LINUX_FS, name="boot"
type=$LINUX_FS, name="root"
EOF
fi
# Check the types now rather than have GRUB fail on them later.
[[ $(sfdisk --part-type "$DISK" 1) == "$FIRST_TYPE" ]] ||
  fail "Partition 1 on $DISK has type $(sfdisk --part-type "$DISK" 1), expected $FIRST_TYPE."
partprobe "$DISK" 2>/dev/null || true
udevadm settle 2>/dev/null || true

mapfile -t PARTS < <(lsblk -lnpo PATH,TYPE "$DISK" | awk '$2=="part"{print $1}')
if [[ $FIRMWARE == uefi ]]; then
  [[ ${#PARTS[@]} -eq 2 ]] || fail "Expected 2 partitions on $DISK, found ${#PARTS[@]}."
  BOOT_PART=${PARTS[0]}
  ROOT_PART=${PARTS[1]}
else
  [[ ${#PARTS[@]} -eq 3 ]] || fail "Expected 3 partitions on $DISK, found ${#PARTS[@]}."
  BOOT_PART=${PARTS[1]}
  ROOT_PART=${PARTS[2]}
fi

ROOT_DEV=$ROOT_PART
LUKS_UUID=
if [[ $ENCRYPT == 1 ]]; then
  progress 6 "Encrypting the disk"
  # The passphrase goes in on stdin only: never on a command line or in the log.
  printf '%s' "$DISK_PASSPHRASE" | cryptsetup luksFormat --type luks2 --batch-mode --key-file - "$ROOT_PART"
  printf '%s' "$DISK_PASSPHRASE" | cryptsetup open --key-file - "$ROOT_PART" "$CRYPT_NAME"
  ROOT_DEV=/dev/mapper/$CRYPT_NAME
  LUKS_UUID=$(cryptsetup luksUUID "$ROOT_PART")
fi

progress 7 "Formatting partitions"
# btrfs, so the system can be snapshotted before every update. Separate subvolumes keep
# your files, the logs, downloaded packages and swap out of those snapshots.
mkfs.btrfs -f -L root "$ROOT_DEV"
mkdir -p "$MNT"
mount "$ROOT_DEV" "$MNT"
for subvolume in @ @home @log @pkg @swap; do
  btrfs subvolume create "$MNT/$subvolume"
done
umount "$MNT"
BTRFS_OPTS=noatime,compress=zstd:1
mount -o "$BTRFS_OPTS,subvol=@" "$ROOT_DEV" "$MNT"
mount --mkdir -o "$BTRFS_OPTS,subvol=@home" "$ROOT_DEV" "$MNT/home"
mount --mkdir -o "$BTRFS_OPTS,subvol=@log" "$ROOT_DEV" "$MNT/var/log"
mount --mkdir -o "$BTRFS_OPTS,subvol=@pkg" "$ROOT_DEV" "$MNT/var/cache/pacman/pkg"
mount --mkdir -o "noatime,subvol=@swap" "$ROOT_DEV" "$MNT/swap"
if [[ $FIRMWARE == uefi ]]; then
  mkfs.fat -F 32 -n BOOT "$BOOT_PART"
  # Readable by root only: it holds the GRUB password hash.
  mount --mkdir -o umask=0077 "$BOOT_PART" "$MNT/boot"
else
  mkfs.ext4 -F -L boot "$BOOT_PART"
  mount --mkdir "$BOOT_PART" "$MNT/boot"
  chmod 700 "$MNT/boot"
fi

#####################################################################################
progress 10 "Installing the base system"

PACKAGES=(
  base "${KERNELS[@]}" linux-firmware mkinitcpio "${UCODE[@]}"
  grub sudo networkmanager git base-devel nano
  pipewire pipewire-pulse wireplumber rtkit bluez bluez-utils
  xdg-user-dirs
  btrfs-progs cryptsetup nftables rsync
)
# Security and privacy tools. Left out with a note if a repository doesn't carry one
# (Arch Linux ARM, used by the test build, lacks a few).
OPTIONAL_PACKAGES=(zram-generator apparmor flatpak arch-audit pacman-contrib libnotify wireguard-tools tor torsocks)
[[ $SIGN_BOOT == 1 ]] && OPTIONAL_PACKAGES+=(sbctl)
[[ $FIRMWARE == uefi ]] && PACKAGES+=(efibootmgr)
[[ $INSTALL_DESKTOP == 1 ]] && PACKAGES+=(hyprland sddm kitty dbus)

pacman -Sy --noconfirm >/dev/null 2>&1 || true
for package in "${OPTIONAL_PACKAGES[@]}"; do
  if pacman -Si "$package" >/dev/null 2>&1; then
    PACKAGES+=("$package")
  else
    echo "Not available here, skipped: $package"
  fi
done

download_monitor &
MONITOR_PID=$!

# Use the whole connection: more downloads at once (pacman's default is 5).
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf

# pacstrap prints one line per package; turn its "(n/total)" counters into progress 20-35.
# It copies the live system's keyring, which also works on Arch Linux ARM.
# Mirrors sometimes stall; a retry reuses the packages already downloaded.
for attempt in 1 2 3; do
  # Without a terminal pacman prints "Total Download Size:  N MiB", then "(i/N) installing
  # <pkg>": downloads move 10-20% (reported by download_monitor), installing 20-35%.
  if pacstrap "$MNT" "${PACKAGES[@]}" 2>&1 | {
    while IFS= read -r line; do
      echo "$line"
      if [[ $line =~ ^Total\ Download\ Size:\ +([0-9]+)(\.[0-9]+)?\ (KiB|MiB|GiB) ]]; then
        case ${BASH_REMATCH[3]} in KiB) unit=1 ;; MiB) unit=1024 ;; *) unit=1048576 ;; esac
        echo "$(( BASH_REMATCH[1] * unit )) $(du -sk "$MNT/var/cache/pacman/pkg" 2>/dev/null | cut -f1)" > "$DOWNLOAD_STATE"
        progress 10 "Downloading packages"
      elif [[ $line =~ ^\(\ *([0-9]+)/([0-9]+)\)\ installing ]]; then
        rm -f "$DOWNLOAD_STATE"
        progress $((20 + 15 * BASH_REMATCH[1] / BASH_REMATCH[2])) "Installing the base system"
      fi
    done
  }; then
    break
  fi
  [[ $attempt -eq 3 ]] && fail "Installing the base system failed. Check the internet connection and see the log."
  rm -f "$DOWNLOAD_STATE"
  progress 10 "Download interrupted, retrying ($attempt of 3)"
  sleep 5
done

#####################################################################################
progress 36 "Configuring the system"

genfstab -U "$MNT" >> "$MNT/etc/fstab"

# PCs with little RAM: add a 4 GB swap file. Compiling the desktop (Quickshell) can need more
# memory than ~4 GB PCs have, and it helps everyday use too. Used right away for the install.
# It lives on the root filesystem, so on an encrypted disk swap is encrypted too.
mem_kb=$(awk '/^MemTotal/{print $2}' /proc/meminfo)
if (( mem_kb < 6 * 1024 * 1024 )); then
  progress 37 "Adding swap space"
  btrfs filesystem mkswapfile --size 4g "$MNT/swap/swapfile"
  swapon "$MNT/swap/swapfile"
  echo "/swap/swapfile none swap defaults 0 0" >> "$MNT/etc/fstab"
fi

ln -sf "/usr/share/zoneinfo/$TIMEZONE" "$MNT/etc/localtime"
in_target hwclock --systohc || true

# Generate the chosen locale, plus en_US as a fallback.
sed -i "s/^#\(${LOCALE//./\\.} \)/\1/; s/^#\(en_US\.UTF-8 \)/\1/" "$MNT/etc/locale.gen"
in_target locale-gen
echo "LANG=$LOCALE" > "$MNT/etc/locale.conf"

# Console keymap if one exists with the same name as the keyboard layout, else US.
# The disk passphrase is typed with this keymap at boot.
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

progress 38 "Applying security and privacy settings"
# Firewall, kernel hardening, network privacy, encrypted DNS, update checks: the files
# under system/ go onto the new system as they are. See system/usr/share/doc/ulmaria/SECURITY.md.
cp -rT --preserve=mode "$INSTALLER_DIR/system" "$MNT"
# The ISO build does not keep file modes, so set the executable ones here.
chmod 755 "$MNT"/usr/local/bin/ulmaria-*
install -Dm644 "$INSTALLER_DIR/pins.env" "$MNT/etc/ulmaria/pins.env"
install -Dm644 "$INSTALLER_DIR/pins-agents.env" "$MNT/etc/ulmaria/pins-agents.env"

# Bluetooth stays installed, but the radio is off until you switch it on.
if [[ -f $MNT/etc/bluetooth/main.conf ]]; then
  sed -i 's/^#\?AutoEnable=.*/AutoEnable=false/' "$MNT/etc/bluetooth/main.conf"
  grep -q '^AutoEnable=false' "$MNT/etc/bluetooth/main.conf" ||
    printf '\n[Policy]\nAutoEnable=false\n' >> "$MNT/etc/bluetooth/main.conf"
fi

enable_services NetworkManager.service bluetooth.service nftables.service apparmor.service \
  systemd-resolved.service systemd-timesyncd.service systemd-oomd.service

# Later downloads and builds on the new system use the whole connection and every CPU core.
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 10/' "$MNT/etc/pacman.conf"
if [[ -f $MNT/etc/makepkg.conf ]]; then
  # shellcheck disable=SC2016  # $(nproc) is for makepkg to run, not this script
  sed -i 's/^#\?MAKEFLAGS=.*/MAKEFLAGS="-j$(nproc)"/' "$MNT/etc/makepkg.conf"
fi
in_target systemctl --global enable ulmaria-updates.timer

progress 40 "Creating your account"
in_target useradd -m -G wheel -s /bin/bash -c "$FULLNAME" "$USERNAME"
printf '%s:%s\n' "$USERNAME" "$PASSWORD" | in_target chpasswd
in_target passwd -l root   # no root login; the user administers with sudo
echo '%wheel ALL=(ALL:ALL) ALL' > "$MNT/etc/sudoers.d/10-wheel"
chmod 440 "$MNT/etc/sudoers.d/10-wheel"

progress 43 "Building the boot image"
# A systemd-based boot image; sd-encrypt asks for the disk passphrase.
HOOKS="base systemd autodetect"
[[ ${#UCODE[@]} -gt 0 ]] && HOOKS+=" microcode"
HOOKS+=" modconf kms keyboard sd-vconsole block"
[[ $ENCRYPT == 1 ]] && HOOKS+=" sd-encrypt"
HOOKS+=" filesystems fsck"
mkdir -p "$MNT/etc/mkinitcpio.conf.d"
echo "HOOKS=($HOOKS)" > "$MNT/etc/mkinitcpio.conf.d/ulmaria.conf"
in_target mkinitcpio -P

#####################################################################################
progress 46 "Installing the GRUB bootloader"

# Point the kernel at the root filesystem by UUID. grub-mkconfig in a chroot sometimes writes
# the device name instead (e.g. /dev/vdb2), which changes once this is the only disk.
ROOT_UUID=$(blkid -s UUID -o value "$ROOT_DEV")
KERNEL_PARAMS="root=UUID=$ROOT_UUID"
[[ $ENCRYPT == 1 ]] && KERNEL_PARAMS+=" rd.luks.name=$LUKS_UUID=$CRYPT_NAME"
# AppArmor on, and kernel memory hardening: zero memory when it is handed out and when it
# is freed, keep allocation caches apart, randomize page and kernel-stack placement.
KERNEL_PARAMS+=" lsm=landlock,lockdown,yama,integrity,apparmor,bpf"
KERNEL_PARAMS+=" slab_nomerge init_on_alloc=1 page_alloc.shuffle=1 randomize_kstack_offset=on"
# Wiping memory again when it is freed keeps secrets out of unused memory, at a cost of a few
# percent of speed; fast mode leaves it out.
[[ $FAST_MODE == 1 ]] || KERNEL_PARAMS+=" init_on_free=1"
# Compressed swap in memory (zram) replaces the kernel's own compressed swap cache.
[[ -e $MNT/usr/lib/systemd/system-generators/zram-generator ]] && KERNEL_PARAMS+=" zswap.enabled=0"
[[ $ARCH == x86_64 ]] && KERNEL_PARAMS+=" vsyscall=none"
[[ -n $EXTRA_KERNEL_PARAMS ]] && KERNEL_PARAMS+=" $EXTRA_KERNEL_PARAMS"

sed -i \
  -e 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=0/' \
  -e 's/^#\?GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=hidden/' \
  -e "s/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR=\"$DISTRO_NAME\"/" \
  -e "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"$KERNEL_PARAMS\"|" \
  -e '/^#\?GRUB_DISABLE_SUBMENU=/d' -e '/^#\?GRUB_TOP_LEVEL=/d' \
  "$MNT/etc/default/grub"
# Every kernel gets its own menu line (hold Shift or press Esc at power-on to see the menu):
# linux-lts starts by default, and the second kernel is there if an update breaks the first.
echo 'GRUB_DISABLE_SUBMENU=y' >> "$MNT/etc/default/grub"
[[ $ARCH == x86_64 ]] && echo 'GRUB_TOP_LEVEL="/boot/vmlinuz-linux-lts"' >> "$MNT/etc/default/grub"
# GRUB doesn't pair Arch Linux ARM's kernel (/boot/Image) with its initramfs, so name it.
if [[ $ARCH == aarch64 ]]; then
  echo 'GRUB_EARLY_INITRD_LINUX_CUSTOM="initramfs-linux.img"' >> "$MNT/etc/default/grub"
fi

# GRUB password: starting the system needs none, but editing a boot entry or opening GRUB's
# command line (the way to get a root shell without logging in) needs the account's name
# and password. GRUB reads the keyboard as a US layout.
GRUB_HASH=$(printf '%s\n%s\n' "$PASSWORD" "$PASSWORD" | in_target grub-mkpasswd-pbkdf2 | awk '/grub\.pbkdf2/{print $NF}')
[[ $GRUB_HASH == grub.pbkdf2.* ]] || fail "Could not create the GRUB password."
cat > "$MNT/etc/grub.d/01_ulmaria_password" <<EOF
#!/bin/sh
cat <<'GRUB'
set superusers="$USERNAME"
password_pbkdf2 $USERNAME $GRUB_HASH
GRUB
EOF
chmod 700 "$MNT/etc/grub.d/01_ulmaria_password"
in_target /usr/local/bin/ulmaria-grub-unrestricted

SECUREBOOT_KEYS=0
SECUREBOOT_ENROLLED=0
if [[ $FIRMWARE == uefi ]]; then
  GRUB_OPTS=(--target="$GRUB_EFI_TARGET" --efi-directory=/boot)
  if [[ $SIGN_BOOT == 1 && -x $MNT/usr/bin/sbctl ]]; then
    # Secure Boot: this computer gets its own signing keys. GRUB and the kernels are signed
    # with them now, and again by sbctl's pacman hook after every update. With Secure Boot on,
    # GRUB only loads its files and the kernel if its "tpm" module vouches for them, which
    # needs a TPM chip; the firmware then checks each kernel's signature.
    in_target sbctl create-keys
    SECUREBOOT_KEYS=1
    GRUB_OPTS+=(--modules=tpm --disable-shim-lock)
  fi
  # A normal boot entry, plus the fallback path so the disk boots even without one.
  in_target grub-install "${GRUB_OPTS[@]}" --bootloader-id="$DISTRO_NAME" || true
  in_target grub-install "${GRUB_OPTS[@]}" --removable
else
  in_target grub-install --target=i386-pc "$DISK"
fi
in_target grub-mkconfig -o /boot/grub/grub.cfg

if [[ $SECUREBOOT_KEYS == 1 ]]; then
  progress 48 "Signing the boot files for Secure Boot"
  while IFS= read -r -d '' file; do
    in_target sbctl sign -s "${file#"$MNT"}"
  done < <(find "$MNT/boot/EFI" -iname '*.efi' -print0; find "$MNT/boot" -maxdepth 1 -name 'vmlinuz-*' -print0)
  # The keys can only be put into the firmware while it is in "setup mode" (the owner of
  # the PC chooses that in the firmware settings). Microsoft's keys are kept alongside, as
  # some graphics cards and docks need them to start.
  setup_mode=$(od -An -t u1 -j4 -N1 /sys/firmware/efi/efivars/SetupMode-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | tr -d ' ' || true)
  if [[ $setup_mode == 1 && ! -e /sys/class/tpm/tpm0 ]]; then
    echo "This PC has no TPM chip: GRUB could not start with Secure Boot on, so the keys are not enrolled."
  elif [[ $setup_mode == 1 ]]; then
    if in_target sbctl enroll-keys --microsoft; then
      SECUREBOOT_ENROLLED=1
      echo "Secure Boot keys enrolled."
    else
      echo "Could not enroll the Secure Boot keys; see SECURITY.md to do it later."
    fi
  else
    echo "The firmware is not in setup mode: Secure Boot keys are ready but not enrolled (see SECURITY.md)."
  fi
fi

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
  # The pinned build recipe names the checksum of the yay binary, which makepkg verifies.
  as_user bash -c "
    set -e
    rm -rf /tmp/yay-bin
    git clone -q https://aur.archlinux.org/yay-bin.git /tmp/yay-bin
    cd /tmp/yay-bin
    git checkout -q --detach '$YAY_BIN_COMMIT'
    makepkg -si --noconfirm
    rm -rf /tmp/yay-bin"
fi

if [[ $INSTALL_BLACKARCH == 1 ]]; then
  progress 53 "Adding the BlackArch repository"
  # This script adds BlackArch's signing key and runs as root: only the reviewed version runs.
  curl -fsSL -o "$MNT/root/strap.sh" https://blackarch.org/strap.sh
  echo "$BLACKARCH_STRAP_SHA256  $MNT/root/strap.sh" | sha256sum -c --quiet - ||
    fail "BlackArch's setup script has changed since this installer was made, so it was not run. Add BlackArch later from blackarch.org, or use a newer installer."
  in_target bash /root/strap.sh
  rm -f "$MNT/root/strap.sh"
fi

#####################################################################################
if [[ $INSTALL_DESKTOP == 1 ]]; then
  progress 55 "Downloading the desktop"
  DOTS_DIR=/home/$USERNAME/.local/share/dots-hyprland
  fetch_commit "$DESKTOP_DOTS" "$DOTS_COMMIT" "$DOTS_DIR"

  # ISOs built by the workflow carry the desktop's packages prebuilt (no compiling here).
  # They are used only if they were built from the pinned commit and match their checksums.
  PREBUILT=$INSTALLER_DIR/desktop-packages
  SETUP_FLAGS="-f -s --skip-backup --skip-plasmaintg"
  if [[ -f $PREBUILT/DOTS_COMMIT && $(<"$PREBUILT/DOTS_COMMIT") == "$DOTS_COMMIT" ]] &&
     (cd "$PREBUILT" && sha256sum -c --quiet SHA256SUMS); then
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
  else
    echo "No usable prebuilt desktop packages; building the desktop here."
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
  # ydotool is switched off on purpose (illogical-impulse's setup enables it): its daemon lets
  # any program you run type and click as you, in every window. SECURITY.md says what needs
  # it and how to switch it back on.
  rm -f "$MNT"/etc/systemd/user/*.wants/ydotool.service "$MNT/home/$USERNAME"/.config/systemd/user/*.wants/ydotool.service
  in_target systemctl --global mask ydotool.service
  echo i2c-dev > "$MNT/etc/modules-load.d/i2c-dev.conf"   # brightness of external monitors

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
  fetch_commit "$DESKTOP_SHELL" "$SHELL_COMMIT" "/home/$USERNAME/.config/quickshell/end4-pC"

  HYPR_CUSTOM=/home/$USERNAME/.config/hypr/custom
  as_user mkdir -p "$HYPR_CUSTOM"
  as_user bash -c "cat >> '$HYPR_CUSTOM/variables.lua'" <<'EOF'

-- Added by the Ulmaria installer: use the end4-pC shell
hl.env("qsConfig", "end4-pC")
EOF
  as_user bash -c "cat >> '$HYPR_CUSTOM/general.lua'" <<EOF

-- Added by the Ulmaria installer: keyboard layout
hl.config({ input = { kb_layout = "$KEYBOARD" } })
EOF
  # Drawing the pointer in software costs a little on every frame, so do it only where it is
  # needed: with hardware cursors, older graphics chips (and virtual machines) hide the pointer
  # until the mouse moves. Decided for the graphics card present now.
  if ! modern_graphics; then
    as_user bash -c "cat >> '$HYPR_CUSTOM/general.lua'" <<'EOF'

-- Added by the Ulmaria installer: draw the pointer in software (older graphics card).
hl.config({ cursor = { no_hardware_cursors = 1 } })
EOF
  fi
  if [[ $FAST_MODE == 1 ]]; then
    as_user bash -c "cat >> '$HYPR_CUSTOM/general.lua'" <<'EOF'

-- Added by the Ulmaria installer (fast mode): no animations, blur or shadows.
hl.config({
    animations = { enabled = false },
    decoration = { blur = { enabled = false }, shadow = { enabled = false } },
})
EOF
  fi
  as_user bash -c "cat >> '$HYPR_CUSTOM/keybinds.lua'" <<'EOF'

-- Added by the Ulmaria installer: open end4-pC settings
hl.bind("SUPER + escape", hl.dsp.global("quickshell:settingsToggle"), {description = "Toggle settings"})
EOF

  progress 93 "Switching off the desktop's background internet use"
  # Out of the box the desktop contacts outside services without being asked. Those are
  # switched off here; features you start yourself (AI chat, web search, online wallpapers)
  # are untouched. SECURITY.md lists each change and how to undo it.
  SHELL_DIR=$MNT/home/$USERNAME/.config/quickshell/end4-pC
  # 1. The bar looked up this computer's public IP address (api.ipify.org) at every login
  #    and every network change. No setting controls it.
  sed -i 's|command: \["curl", "-fsS", "--max-time", "5", "https://api.ipify.org"\]|command: ["true"] // Ulmaria: no public IP lookup|' \
    "$SHELL_DIR/services/Network.qml"
  # 2. Every song played was sent (title, artist) to lyrics websites. No setting controls it.
  sed -i 's|^\( *\)function restartLyrics() {$|&\n\1    root.status = "no_info"; return // Ulmaria: no automatic lyrics lookup|' \
    "$SHELL_DIR/services/LyricsService.qml"
  if grep -q 'api\.ipify\.org' "$SHELL_DIR/services/Network.qml" ||
     ! grep -q 'Ulmaria: no automatic lyrics lookup' "$SHELL_DIR/services/LyricsService.qml"; then
    fail "The end4-pC shell changed and its privacy patches no longer apply (engine/install.sh)."
  fi
  # 3. The location agent that lets the desktop ask for this computer's position.
  sed -i 's|^\( *\)\(hl\.exec_cmd(.*start_geoclue_agent\.sh.*\)$|\1-- \2 -- Ulmaria: no location agent|' \
    "$MNT/home/$USERNAME/.config/hypr/hyprland/execs.lua" || true
  # 4. Settings: no update counter (ulmaria-updates.timer checks once a day instead) and no
  #    location for the weather widget. Merged into the settings file if one exists.
  as_user python3 - "/home/$USERNAME/.config/illogical-impulse/config.json" <<'EOF'
import json, os, sys
path = sys.argv[1]
try:
    with open(path) as f:
        config = json.load(f)
except (OSError, ValueError):
    config = {}
config.setdefault("updates", {})["enableCheck"] = False
config.setdefault("bar", {}).setdefault("weather", {})["enableGPS"] = False
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w") as f:
    json.dump(config, f, indent=2)
EOF
fi

#####################################################################################
if [[ $INSTALL_LEGACY_AGENTS == 1 && $ARCH == x86_64 ]]; then
  progress 95 "Installing the AI coding agents for older processors"
  # Pinned release files of github.com/Ulmaria/legacy-cpu-agents, each checked against the
  # checksum in pins-agents.env. They go to /opt/legacy-cpu-agents with commands in /usr/local/bin.
  AGENTS=$MNT/opt/legacy-cpu-agents
  AGENTS_TMP=$(mktemp -d)
  fetch_agent() {   # <release tag> <file> <sha256>
    curl -fsSL --retry 3 -o "$AGENTS_TMP/$2" \
      "https://github.com/Ulmaria/legacy-cpu-agents/releases/download/$1/$2"
    echo "$3  $AGENTS_TMP/$2" | sha256sum -c --quiet -
  }
  # All three at the same time.
  fetch_agent "$LEGACY_BUN_TAG" bun-linux-x64-legacy.tgz "$LEGACY_BUN_SHA256" & bun_pid=$!
  fetch_agent "$LEGACY_OPENCODE_TAG" opencode-linux-x64-legacy.tar.gz "$LEGACY_OPENCODE_SHA256" & opencode_pid=$!
  fetch_agent "$LEGACY_CLINE_TAG" cline-linux-x64-legacy.tar.gz "$LEGACY_CLINE_SHA256" & cline_pid=$!
  agents_ok=1
  for pid in "$bun_pid" "$opencode_pid" "$cline_pid"; do wait "$pid" || agents_ok=0; done
  [[ $agents_ok == 1 ]] ||
    fail "An AI coding agent could not be downloaded, or does not match its checksum in pins-agents.env."
  rm -rf "$AGENTS"
  mkdir -p "$AGENTS/bin" "$MNT/usr/local/bin"
  tar -xzf "$AGENTS_TMP/bun-linux-x64-legacy.tgz" -C "$AGENTS_TMP"
  install -m755 "$AGENTS_TMP/package/bin/bun" "$AGENTS/bin/bun"
  tar -xzf "$AGENTS_TMP/opencode-linux-x64-legacy.tar.gz" -C "$AGENTS_TMP"
  install -m755 "$AGENTS_TMP/opencode" "$AGENTS/bin/opencode"
  tar -xzf "$AGENTS_TMP/cline-linux-x64-legacy.tar.gz" -C "$AGENTS" --no-same-owner
  chmod -R go-w "$AGENTS"
  ln -sf /opt/legacy-cpu-agents/bin/bun "$MNT/usr/local/bin/bun"
  ln -sf /opt/legacy-cpu-agents/bin/bun "$MNT/usr/local/bin/bunx"
  ln -sf /opt/legacy-cpu-agents/bin/opencode "$MNT/usr/local/bin/opencode"
  ln -sf /opt/legacy-cpu-agents/cli-linux-x64/bin/cline "$MNT/usr/local/bin/cline"
  # opencode's self-update would fetch the official build, which cannot run on these
  # processors (Cline's is switched off in this build).
  echo 'OPENCODE_DISABLE_AUTOUPDATE=1' >> "$MNT/etc/environment"
  rm -rf "$AGENTS_TMP"
fi

progress 96 "Finishing up"
in_target xdg-user-dirs-update 2>/dev/null || true

# Apps from Flathub run sandboxed; the store is set up, nothing is installed from it.
if [[ -x $MNT/usr/bin/flatpak ]]; then
  in_target flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo ||
    echo "Could not add Flathub now; add it later with: flatpak remote-add flathub https://dl.flathub.org/repo/flathub.flatpakrepo"
fi

# Snapshots: one before and one after every pacman transaction, the last 10 kept. Installed
# last, so the install's own package steps don't each make one.
if in_target pacman -S --noconfirm --needed snapper snap-pac; then
  in_target snapper --no-dbus -c root create-config /
  sed -i -e 's/^TIMELINE_CREATE=.*/TIMELINE_CREATE="no"/' \
         -e 's/^NUMBER_LIMIT=.*/NUMBER_LIMIT="10"/' \
         -e 's/^NUMBER_LIMIT_IMPORTANT=.*/NUMBER_LIMIT_IMPORTANT="5"/' "$MNT/etc/snapper/configs/root"
  enable_services snapper-cleanup.timer
  mkdir -p "$MNT/.bootbackup"
  rsync -a --delete --exclude=/EFI --exclude=/grub "$MNT/boot/" "$MNT/.bootbackup/"
  in_target snapper --no-dbus -c root create --description "Fresh install" || true
else
  echo "Snapshots are not available here (snapper could not be installed)."
fi

# DNS goes through systemd-resolved (encrypted, see resolved.conf.d). Done last: until
# here the new system used the live system's DNS settings.
if [[ -e $MNT/usr/lib/systemd/system/systemd-resolved.service ]]; then
  rm -f "$MNT/etc/resolv.conf"
  ln -s /run/systemd/resolve/stub-resolv.conf "$MNT/etc/resolv.conf"
fi

# What was installed, for ulmaria-check.
cat > "$MNT/etc/ulmaria/install.conf" <<EOF
ARCH=$ARCH
FIRMWARE=$FIRMWARE
ENCRYPTED=$ENCRYPT
FAST_MODE=$FAST_MODE
LEGACY_AGENTS=$([[ -x $MNT/opt/legacy-cpu-agents/bin/opencode ]] && echo 1 || echo 0)
DESKTOP=$INSTALL_DESKTOP
SECUREBOOT_KEYS=$SECUREBOOT_KEYS
SECUREBOOT_ENROLLED=$SECUREBOOT_ENROLLED
EOF

rm -f "$MNT/etc/sudoers.d/99-installer"
progress 100 "Done"
# The passwords never appear in the log: they are only passed to commands on stdin.
install -Dm600 "$LOG" "$MNT/var/log/ulmaria-install.log"
sync
