#!/usr/bin/env bash
# pacman settings for the ARM test build's live system. pacstrap copies them into the installed
# system, so they also apply to the install itself.
#
# Arch Linux ARM mirrors sometimes stall mid-download. Keep pacman's download timeout (a stalled
# file then fails after ~10 s) and list several mirrors, so pacman moves on to the next one.
set -euo pipefail
sed -i '/^DisableDownloadTimeout/d' /etc/pacman.conf
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 3/' /etc/pacman.conf
for m in fr de de3 dk; do
  sed -i "s|^# *\(Server = http://$m\.mirror\.archlinuxarm\.org/\)|\1|" /etc/pacman.d/mirrorlist
done
grep '^Server' /etc/pacman.d/mirrorlist
