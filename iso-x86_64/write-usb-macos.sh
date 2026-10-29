#!/bin/bash
# Write the Ulmaria ISO to a USB stick on macOS. ERASES THE WHOLE STICK.
#
#   write-usb-macos.sh <ulmaria.iso> <disk>      e.g.  write-usb-macos.sh out/ulmaria-*.iso disk4
#
# Find the disk with:  diskutil list external physical
set -euo pipefail
ISO=${1:?usage: write-usb-macos.sh <iso> <disk, e.g. disk4>}
DISK=${2:?usage: write-usb-macos.sh <iso> <disk, e.g. disk4>}
DISK=${DISK#/dev/}

[[ -f $ISO ]] || { echo "No such ISO: $ISO"; exit 1; }
info=$(diskutil info "$DISK") || { echo "No such disk: $DISK"; exit 1; }

# Refuse anything that isn't an external, removable, whole disk.
grep -q 'Device Location: *External' <<<"$info" || { echo "$DISK is not an external disk; refusing."; exit 1; }
grep -q -E 'Removable Media: *(Removable|Yes)' <<<"$info" || { echo "$DISK is not removable media; refusing."; exit 1; }
grep -q 'Whole: *Yes' <<<"$info" || { echo "$DISK is a partition, not a whole disk; refusing."; exit 1; }

size=$(awk -F': *' '/Disk Size/{sub(/ \(.*/, "", $2); print $2; exit}' <<<"$info")
name=$(awk -F': *' '/Media Name/{print $2; exit}' <<<"$info")
echo "ISO:   $ISO ($(du -h "$ISO" | cut -f1))"
echo "Disk:  /dev/$DISK  $name  $size"
echo
read -r -p "Everything on /dev/$DISK will be erased. Type ERASE to continue: " answer
[[ $answer == ERASE ]] || { echo "Cancelled."; exit 1; }

diskutil unmountDisk "/dev/$DISK"
echo "Writing (a few minutes; press Ctrl+T to see progress)..."
sudo dd if="$ISO" of="/dev/r$DISK" bs=4m
sync
diskutil eject "/dev/$DISK"
echo "Done: the USB stick is ready. Plug it into the PC and boot from it."
