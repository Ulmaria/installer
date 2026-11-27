#!/usr/bin/env bash
# Prebuild the end4-pC desktop's packages so installs don't compile anything.
# Run as root in a throwaway x86_64 Arch Linux container (the ISO workflow does this):
#
#   ./build-desktop-packages.sh        -> desktop-packages/*.pkg.tar.zst + DOTS_COMMIT
#
# It runs illogical-impulse's own installer (dependencies step only), which builds its
# meta packages and their AUR dependencies (Quickshell, MicroTeX, fonts, themes...), then
# keeps every package it built. The installer installs these with pacman -U and runs the
# illogical-impulse setup at the same DOTS_COMMIT with --skip-alldeps.
set -euo pipefail
cd "$(dirname "$0")"
OUT=$PWD/desktop-packages
DOTS_REPO=https://github.com/end-4/dots-hyprland.git
BUILDER=builder

[[ $EUID -eq 0 ]] || { echo "Run as root (in a container)."; exit 1; }
[[ $(uname -m) == x86_64 ]] || { echo "Build this on x86_64."; exit 1; }

pacman -Syu --noconfirm --needed base-devel git sudo
id "$BUILDER" &>/dev/null || useradd -m "$BUILDER"
# makepkg refuses to run as root, and yay's --sudoloop needs sudo without any prompt.
printf '%s\n' "$BUILDER ALL=(ALL:ALL) NOPASSWD: ALL" "Defaults:$BUILDER !authenticate" > /etc/sudoers.d/90-builder
chmod 440 /etc/sudoers.d/90-builder

home=/home/$BUILDER
dots=$home/dots-hyprland
rm -rf "$dots"
# Exactly the commit named in pins.env; the install engine only accepts packages built from it.
# shellcheck source=../pins.env
source ../pins.env
sudo -u "$BUILDER" bash -c "set -e; git init -q '$dots'; cd '$dots'; git remote add origin '$DOTS_REPO'
                            git fetch -q --depth 1 origin '$DOTS_COMMIT'; git checkout -q -B main FETCH_HEAD"
commit=$(sudo -u "$BUILDER" git -C "$dots" rev-parse HEAD)   # as the owner: git refuses root here
[[ $commit == "$DOTS_COMMIT" ]] || { echo "Got $commit, expected $DOTS_COMMIT."; exit 1; }
echo "illogical-impulse at $commit"

# Dependencies step only. In -f mode a failed command waits for "Repeat/Exit/Ignore" on stdin;
# "e" makes it exit instead of hanging.
sudo -u "$BUILDER" bash -c "cd '$dots' && yes e | ./setup install -f --skip-allgreeting --skip-allsetups --skip-allfiles --skip-plasmaintg"

rm -rf "$OUT"
mkdir -p "$OUT"
# illogical-impulse's own packages (built in its sdata/dist-arch/*/) and the AUR packages yay built.
find "$dots/sdata/dist-arch" "$home/.cache/yay" -name '*.pkg.tar.zst' ! -name '*-debug-*' \
  -exec cp -v {} "$OUT/" \;
echo "$commit" > "$OUT/DOTS_COMMIT"
# The install engine checks the packages against this list before installing them.
(cd "$OUT" && sha256sum -- *.pkg.tar.zst > SHA256SUMS)

count=$(find "$OUT" -name '*.pkg.tar.zst' | wc -l)
(( count > 0 )) || { echo "No packages were built."; exit 1; }
echo "Prebuilt $count packages:"
ls -lh "$OUT"
grep -q quickshell <(ls "$OUT") || { echo "Quickshell is missing from the prebuilt packages."; exit 1; }
