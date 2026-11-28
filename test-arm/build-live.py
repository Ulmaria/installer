#!/usr/bin/env python3
"""Build the ARM test build of the live installer: test-arm/live.qcow2.

Like ../../build-void.py: boots the Alpine live ISO as a helper VM, logs in on the
serial console, unpacks Arch Linux ARM onto a blank disk and runs live/setup-live.sh
inside it. The result boots via UEFI + GRUB into Hyprland with the installer open.

Helper VM disks: vda = Alpine ISO, vdb = new live disk,
                 vdc = Arch Linux ARM tarball (raw), vdd = installer files (raw tar).
"""
import os, re, select, subprocess, sys, tarfile, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent                       # installer/
CACHE = HERE / "cache"
FW = "/opt/homebrew/share/qemu/edk2-aarch64-code.fd"
ALPINE_ISO_URL = "https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/aarch64/alpine-virt-3.24.3-aarch64.iso"
ALPINE_REPO = "https://dl-cdn.alpinelinux.org/alpine/v3.24"
ALARM = CACHE / "ArchLinuxARM-aarch64-latest.tar.gz"
PAYLOAD = CACHE / "payload.tar"
DISK = HERE / "live.qcow2"
DISK_GB = 24


def patch_steps():
    """--patch: refresh the installer files and the GRUB setup on an existing live.qcow2."""
    payload_size = PAYLOAD.stat().st_size
    return [
        "modprobe ext4 && modprobe vfat && mount -t ext4 /dev/vdb2 /mnt && mount -t vfat /dev/vdb1 /mnt/boot/efi",
        f"rm -rf /mnt/opt/ulmaria-installer && mkdir -p /mnt/opt/ulmaria-installer && head -c {payload_size} /dev/vdd | tar -x -C /mnt/opt/ulmaria-installer",
        "install -m755 /mnt/opt/ulmaria-installer/live/ulmaria-installer /mnt/usr/local/bin/ && "
        "install -m644 /mnt/opt/ulmaria-installer/live/hyprland.lua /mnt/home/live/.config/hypr/hyprland.lua && "
        "install -m644 /mnt/opt/ulmaria-installer/live/bash_profile /mnt/home/live/.bash_profile && chown -R 1000:1000 /mnt/home/live",
        "for d in proc sys dev; do mount -o bind /$d /mnt/$d; done",
        "chroot /mnt /usr/bin/bash /opt/ulmaria-installer/live/configure-pacman.sh",
        "chroot /mnt /usr/bin/bash -c '"
        "sed -i \"s/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT=\\\"root=LABEL=LIVE_ROOT console=ttyAMA0 console=tty1\\\"/\" /etc/default/grub && "
        "(grep -q ^GRUB_EARLY_INITRD_LINUX_CUSTOM /etc/default/grub || echo GRUB_EARLY_INITRD_LINUX_CUSTOM=\\\"initramfs-linux.img\\\" >> /etc/default/grub) && "
        "grub-mkconfig -o /boot/grub/grub.cfg' && grep -E '^\\s*(linux|initrd)' /mnt/boot/grub/grub.cfg | head -4",
        "sync; fuser -km /mnt 2>/dev/null; sleep 1; for d in dev sys proc; do umount /mnt/$d; done && umount /mnt/boot/efi && umount /mnt",
    ]


def make_payload():
    with tarfile.open(PAYLOAD, "w") as tar:
        for part in ("app", "engine", "live", "sddm", "system", "pins.env", "pins-agents.env"):
            tar.add(ROOT / part, arcname=part,
                    filter=lambda t: None if "__pycache__" in t.name or t.name.endswith(".pyc") else t)


def prepare():
    CACHE.mkdir(exist_ok=True)
    iso = CACHE / "alpine.iso"
    if not iso.exists():
        subprocess.run(["curl", "-fSL", "-o", str(iso), ALPINE_ISO_URL], check=True)
    if not (CACHE / "boot" / "vmlinuz-virt").exists():
        subprocess.run(["tar", "-xf", str(iso), "-C", str(CACHE), "boot/vmlinuz-virt", "boot/initramfs-virt"], check=True)
    if not ALARM.exists():
        sys.exit(f"missing {ALARM}")
    make_payload()   # installer files, without the Mac dev environment
    subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", str(DISK), f"{DISK_GB}G"], check=True)


def steps():
    alarm_size, payload_size = ALARM.stat().st_size, PAYLOAD.stat().st_size
    sectors = DISK_GB * 1024**3 // 512
    return [
        "ip link set lo up && ip link set eth0 up && udhcpc -i eth0 -q -n -t 10",
        f"printf '{ALPINE_REPO}/main\\n{ALPINE_REPO}/community\\n' > /etc/apk/repositories",
        "apk update -q && apk add -q e2fsprogs dosfstools sfdisk libarchive-tools",
        # refuse to touch anything but the blank live disk
        f"[ $(cat /sys/block/vdb/size) = {sectors} ] && [ -z \"$(blkid /dev/vdb)\" ]",
        "printf 'label: gpt\\nsize=512MiB, type=U\\ntype=L\\n' | sfdisk -q /dev/vdb && mdev -s && ls /dev/vdb1 /dev/vdb2",
        "mkfs.vfat -F32 -n LIVE_EFI /dev/vdb1 && mkfs.ext4 -F -q -L LIVE_ROOT /dev/vdb2",
        "modprobe ext4 && modprobe vfat && mount -t ext4 /dev/vdb2 /mnt",
        f"head -c {alarm_size} /dev/vdc | bsdtar -xpf - -C /mnt && ls /mnt/boot",
        "mkdir -p /mnt/boot/efi && mount -t vfat /dev/vdb1 /mnt/boot/efi",
        f"mkdir -p /mnt/opt/ulmaria-installer && head -c {payload_size} /dev/vdd | tar -x -C /mnt/opt/ulmaria-installer && ls /mnt/opt/ulmaria-installer",
        "for d in proc sys dev dev/pts; do mount -o bind /$d /mnt/$d; done && rm -f /mnt/etc/resolv.conf && cp /etc/resolv.conf /mnt/etc/",
        "chroot /mnt /usr/bin/bash /opt/ulmaria-installer/live/setup-live.sh > /root/setup.log 2>&1; rc=$?; tail -25 /root/setup.log; (exit $rc)",
        "cp /root/setup.log /mnt/root/ 2>/dev/null; ls -lh /mnt/boot /mnt/boot/efi/EFI/BOOT && grep -m1 'linux.*root=' /mnt/boot/grub/grub.cfg",
        # pacman-key leaves gpg-agent running inside the chroot; stop it so the disk can be unmounted
        "sync; fuser -km /mnt 2>/dev/null; sleep 1; for d in dev/pts dev sys proc; do umount /mnt/$d; done && umount /mnt/boot/efi && umount /mnt",
    ]


def main():
    patch = "--patch" in sys.argv
    if patch:
        make_payload()
    else:
        prepare()
    cmd = ["qemu-system-aarch64", "-machine", "virt,accel=hvf", "-cpu", "host", "-smp", "6", "-m", "6144",
           "-nographic", "-nic", "user,model=virtio-net-pci", "-device", "virtio-rng-pci",
           "-kernel", str(CACHE / "boot/vmlinuz-virt"), "-initrd", str(CACHE / "boot/initramfs-virt"),
           "-append", "modules=loop,squashfs,sd-mod,usb-storage console=ttyAMA0 quiet",
           "-drive", f"file={CACHE / 'alpine.iso'},media=cdrom,readonly=on",
           "-drive", f"file={DISK},if=virtio",
           "-drive", f"file={ALARM},if=virtio,format=raw,readonly=on",
           "-drive", f"file={PAYLOAD},if=virtio,format=raw,readonly=on"]
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (HERE / "logs").mkdir(exist_ok=True)
    log = open(HERE / "logs" / "build-live.log", "wb")
    buf = b""

    def expect(pat, timeout):
        nonlocal buf
        rx, t0 = re.compile(pat), time.monotonic()
        while time.monotonic() - t0 < timeout:
            m = rx.search(buf)
            if m:
                out, buf = buf[:m.end()], buf[m.end():]
                return out, m
            r, _, _ = select.select([p.stdout], [], [], 1)
            if r:
                chunk = os.read(p.stdout.fileno(), 65536)
                if not chunk:
                    break
                log.write(chunk); log.flush()
                buf += chunk
        sys.exit(f"timeout waiting for {pat!r}; see test-arm/logs/build-live.log")

    def send(s):
        p.stdin.write(s.encode() + b"\r"); p.stdin.flush()

    try:
        expect(rb"login: ?$", 120); send("root")
        expect(rb"# ?$", 30)
        all_steps = patch_steps() if patch else steps()
        for i, step in enumerate(all_steps):
            print(f"[{i + 1}/{len(all_steps)}] {step[:100]}", flush=True)
            send(f"{step}; echo __RC=$?__")
            out, m = expect(rb"__RC=(\d+)__", 3600)
            if m.group(1) != b"0":
                print(out.decode(errors="replace")[-4000:])
                sys.exit(f"step failed (rc={m.group(1).decode()})")
        print(out.decode(errors="replace")[-1500:])
        send("poweroff")
        p.wait(timeout=60)
        print(f"built {DISK}")
    finally:
        if p.poll() is None:
            p.kill()


if __name__ == "__main__":
    main()
