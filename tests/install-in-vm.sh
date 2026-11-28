#!/usr/bin/env bash
# Runs the install engine for real: boots Arch's official cloud image in a VM (a stand-in
# for the live ISO), installs Ulmaria onto a blank second disk, and leaves that disk in
# $WORK/target.qcow2 for boot-and-check.py.
#
#   tests/install-in-vm.sh <uefi|bios> <encrypt 0|1> <desktop 0|1>
#
# TPM=0 in the environment gives a UEFI VM without a TPM chip (default: with one).
#
# Needs qemu, OVMF, cloud-localds (cloud-image-utils) and an x86_64 host; uses KVM when
# /dev/kvm is usable. Logs go to $WORK/logs. With desktop=1, prebuilt packages are taken
# from iso-x86_64/desktop-packages if present (otherwise the desktop is compiled: slow).
set -euo pipefail
FIRMWARE=${1:?uefi or bios}
ENCRYPT=${2:?0 or 1}
DESKTOP=${3:-0}
HERE=$(cd "$(dirname "$0")" && pwd)
INSTALLER=$(cd "$HERE/.." && pwd)
WORK=${WORK:-$HERE/work}
CACHE=${CACHE:-$HERE/cache}
IMAGE_URL=https://geo.mirror.pkgbuild.com/images/latest/Arch-Linux-x86_64-cloudimg.qcow2
SSH_PORT=${SSH_PORT:-2222}
# Throwaway credentials of the test system (boot-and-check.py uses the same).
TEST_USER=tester
TEST_PASSWORD='Test-Passw0rd-42'

mkdir -p "$WORK/logs" "$CACHE"
cd "$WORK"

# ---- the helper VM's disk: Arch's cloud image (downloaded once, then reused from the cache)
if [[ ! -s $CACHE/arch-cloudimg.qcow2 ]]; then
  curl -fL --retry 5 -o "$CACHE/arch-cloudimg.qcow2.part" "$IMAGE_URL"
  curl -fL --retry 5 -o "$CACHE/arch-cloudimg.qcow2.SHA256" "$IMAGE_URL.SHA256"
  (cd "$CACHE" && echo "$(awk '{print $1}' arch-cloudimg.qcow2.SHA256)  arch-cloudimg.qcow2.part" | sha256sum -c -)
  mv "$CACHE/arch-cloudimg.qcow2.part" "$CACHE/arch-cloudimg.qcow2"
fi
rm -rf helper.qcow2 target.qcow2 seed.img vars.fd tpm
qemu-img create -q -f qcow2 -b "$CACHE/arch-cloudimg.qcow2" -F qcow2 helper.qcow2 24G
qemu-img create -q -f qcow2 target.qcow2 32G

# ---- log in to the helper VM with a throwaway key
rm -f id_test id_test.pub
ssh-keygen -q -t ed25519 -N '' -f id_test
cat > user-data <<EOT
#cloud-config
ssh_authorized_keys:
  - $(cat id_test.pub)
EOT
cloud-localds seed.img user-data

# ---- firmware. UEFI uses OVMF with Secure Boot support and empty variables, which is
# "setup mode": the engine should enroll its keys, and the installed system must then
# start with Secure Boot enforcing.
# shellcheck source=qemu-args.sh
source "$HERE/qemu-args.sh"
qemu_args "$FIRMWARE" "${TPM:-1}"   # sets QEMU_ARGS; creates vars.fd for UEFI

qemu-system-x86_64 "${QEMU_ARGS[@]}" -m 4096 \
  -drive file=helper.qcow2,if=virtio,format=qcow2 \
  -drive file=target.qcow2,if=virtio,format=qcow2 \
  -drive file=seed.img,if=virtio,format=raw \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:"$SSH_PORT"-:22 -device virtio-net-pci,netdev=n0 \
  -display none -serial file:logs/helper-serial.log -daemonize -pidfile helper.pid
trap 'kill "$(cat helper.pid 2>/dev/null)" 2>/dev/null || true' EXIT

SSH=(ssh -i id_test -p "$SSH_PORT" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
     -o LogLevel=ERROR -o ConnectTimeout=5 -o ServerAliveInterval=30 arch@127.0.0.1)
echo "Waiting for the helper VM..."
for i in $(seq 1 120); do
  "${SSH[@]}" true 2>/dev/null && break
  [[ $i -eq 120 ]] && { echo "The helper VM did not come up; see logs/helper-serial.log"; exit 1; }
  sleep 5
done
"${SSH[@]}" 'cloud-init status --wait >/dev/null 2>&1 || true; uname -r
  [ -d /sys/firmware/efi ] && echo "booted: UEFI" || echo "booted: BIOS"; [ -e /sys/class/tpm/tpm0 ] && echo "TPM: yes" || echo "TPM: no"'

# ---- what the live ISO has that the cloud image lacks
"${SSH[@]}" 'sudo systemctl start pacman-init.service 2>/dev/null || true
  sudo pacman -Sy --noconfirm archlinux-keyring >/dev/null &&
  sudo pacman -S --noconfirm --needed arch-install-scripts btrfs-progs cryptsetup dosfstools e2fsprogs \
    grub efibootmgr git rsync python >/dev/null && echo "helper tools installed"'

# ---- the installer, laid out as on the ISO
PAYLOAD=(-C "$INSTALLER" app engine live sddm system pins.env pins-agents.env)
if [[ $DESKTOP == 1 && -f $INSTALLER/iso-x86_64/desktop-packages/DOTS_COMMIT ]]; then
  PAYLOAD+=(-C "$INSTALLER/iso-x86_64" desktop-packages)
fi
tar --exclude=__pycache__ -cf - "${PAYLOAD[@]}" |
  "${SSH[@]}" 'sudo mkdir -p /opt/ulmaria-installer && sudo tar -C /opt/ulmaria-installer --no-same-owner -xf -'

"${SSH[@]}" "sudo install -m600 /dev/stdin /root/settings.env" <<EOT
DISK=/dev/vdb
HOSTNAME=ulmaria
USERNAME=$TEST_USER
FULLNAME='Test User'
PASSWORD='$TEST_PASSWORD'
LOCALE=en_US.UTF-8
KEYBOARD=us
TIMEZONE=UTC
INSTALL_DESKTOP=$DESKTOP
INSTALL_YAY=1
INSTALL_BLACKARCH=0
INSTALL_LEGACY_AGENTS=${LEGACY_AGENTS:-0}
ENCRYPT=$ENCRYPT
EXTRA_KERNEL_PARAMS='console=tty0 console=ttyS0,115200'
EOT

echo "Installing (firmware=$FIRMWARE encrypt=$ENCRYPT desktop=$DESKTOP)..."
status=0
"${SSH[@]}" 'sudo bash /opt/ulmaria-installer/engine/install.sh /root/settings.env' > logs/install.log 2>&1 || status=$?
grep -E '^::(progress|error)' logs/install.log | awk '!seen[$0]++' | tail -n 60
if [[ $status -ne 0 ]] || ! grep -q '^::progress 100 ' logs/install.log; then
  echo "INSTALL FAILED (exit $status). Last lines of the log:"
  tail -n 80 logs/install.log
  exit 1
fi
"${SSH[@]}" 'sudo poweroff' 2>/dev/null || true
for _ in $(seq 1 30); do kill -0 "$(cat helper.pid 2>/dev/null)" 2>/dev/null || break; sleep 2; done
echo "Install finished: $WORK/target.qcow2"
