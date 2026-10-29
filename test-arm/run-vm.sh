#!/bin/bash
# Start the ARM test VM.
#
#   run-vm.sh live      boot the live installer (live.qcow2) with a blank 40 GB target disk
#   run-vm.sh target    boot the installed system from target.qcow2 alone
#
# Add --window to see the screen in a window on the Mac (default: headless, for vmctl.py).
# Control sockets: test-arm/run/qmp.sock (QMP) and test-arm/run/serial.sock (root shell).
set -euo pipefail
cd "$(dirname "$0")"
MODE=${1:?usage: run-vm.sh live|target [--window]}
DISPLAY_OPT="-display none"
# zoom-to-fit: drag the window bigger and the VM screen scales with it (no need for full screen,
# where macOS shortcuts don't reach the Mac). Close the window or run `vmctl.py quit` to stop.
[[ ${2:-} == --window ]] && DISPLAY_OPT="-display cocoa,zoom-to-fit=on,full-grab=off"

mkdir -p run logs
rm -f run/qmp.sock run/serial.sock
FW=/opt/homebrew/share/qemu/edk2-aarch64-code.fd
# A writable copy of the UEFI variable store, so boot entries survive reboots like on a real PC.
[[ -f run/vars.fd ]] || { dd if=/dev/zero of=run/vars.fd bs=1m count=64 2>/dev/null; }

case $MODE in
  live)
    rm -f target.qcow2 run/vars.fd
    dd if=/dev/zero of=run/vars.fd bs=1m count=64 2>/dev/null
    qemu-img create -q -f qcow2 target.qcow2 40G
    DRIVES=(-drive "file=live.qcow2,if=virtio,snapshot=on" -drive "file=target.qcow2,if=virtio")
    ;;
  target)
    DRIVES=(-drive "file=target.qcow2,if=virtio")
    ;;
  *) echo "unknown mode $MODE"; exit 1 ;;
esac

exec qemu-system-aarch64 -machine virt,accel=hvf -cpu host -smp 6 -m 8192 \
  -drive "if=pflash,format=raw,readonly=on,file=$FW" -drive "if=pflash,format=raw,file=run/vars.fd" \
  "${DRIVES[@]}" \
  -nic user,model=virtio-net-pci -device virtio-rng-pci \
  -device virtio-gpu-pci,xres=1280,yres=800 -device virtio-keyboard-pci -device virtio-tablet-pci \
  $DISPLAY_OPT \
  -qmp unix:run/qmp.sock,server=on,wait=off \
  -chardev socket,id=ser,path=run/serial.sock,server=on,wait=off,logfile=logs/serial-$MODE.log \
  -serial chardev:ser
