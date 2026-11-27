#!/usr/bin/env bash
# Prepares a GitHub Actions Ubuntu runner for the VM tests: KVM access and the tools.
set -euo pipefail
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules >/dev/null
sudo udevadm control --reload-rules
sudo udevadm trigger --name-match=kvm
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-system-x86 qemu-utils ovmf cloud-image-utils python3-pexpect swtpm >/dev/null
if [[ -w /dev/kvm ]]; then echo "KVM available"; else echo "::warning::No KVM on this runner: the VM tests will be slow"; fi
# Key of the weekly cache of Arch's cloud image.
echo "week=$(date +%G-%V)" >> "${GITHUB_ENV:-/dev/null}"
