#!/usr/bin/env python3
"""Boots the disk made by install-in-vm.sh and runs `ulmaria-check` on it.

    tests/boot-and-check.py <uefi|bios> <encrypt 0|1>

Drives the VM's serial console: types the disk passphrase when asked, logs in, runs the
checks as root and prints their output. Everything the console showed is kept in
$WORK/logs/target-serial.log. Exit status 0 only if the system started and no check failed.
TPM=0 in the environment: as for install-in-vm.sh.
"""
import os
import re
import subprocess
import sys
from pathlib import Path

import pexpect

HERE = Path(__file__).resolve().parent
WORK = Path(os.environ.get("WORK", HERE / "work"))
USER, PASSWORD = "tester", "Test-Passw0rd-42"   # as in install-in-vm.sh


def main():
    firmware, encrypt = sys.argv[1], sys.argv[2] == "1"
    tpm = os.environ.get("TPM", "1") == "1"
    os.chdir(WORK)
    args = subprocess.run(
        ["bash", "-c", f'source "{HERE}/qemu-args.sh"; qemu_args {firmware} {os.environ.get("TPM", "1")}; printf "%s\\n" "${{QEMU_ARGS[@]}}"'],
        check=True, capture_output=True, text=True).stdout.split("\n")[:-1]
    cmd = ["qemu-system-x86_64", *args, "-m", "4096",
           "-drive", "file=target.qcow2,if=virtio,format=qcow2",
           "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0",
           "-display", "none", "-serial", "stdio", "-monitor", "none"]
    log = open(WORK / "logs" / "target-serial.log", "wb")
    vm = pexpect.spawn(cmd[0], cmd[1:], timeout=600, logfile=log)
    problems = []
    try:
        if encrypt:
            vm.expect("Please enter passphrase for disk")
            print("asked for the disk passphrase: yes")
            vm.sendline(PASSWORD)
        index = vm.expect([r"ulmaria login:", "Please enter passphrase for disk"])
        if index == 1:
            problems.append("the disk passphrase was asked for although encryption is off"
                            if not encrypt else "the disk passphrase was not accepted")
            raise RuntimeError(problems[-1])
        print("reached the login prompt: yes")
        vm.sendline(USER)
        vm.expect("Password:")
        vm.sendline(PASSWORD)
        vm.expect(r"\$ ")
        # A marker that only appears in output, never in the echoed command line.
        vm.sendline("stty -echo cols 250; echo RE''ADY")
        vm.expect("READY")
        # Give late services (network, DNS, timers) a moment before judging the system.
        vm.sendline("sleep 20; systemctl is-system-running --wait; echo SETT''LED")
        vm.expect("SETTLED", timeout=300)
        vm.sendline(f"echo '{PASSWORD}' | sudo -S -p '' ulmaria-check; echo CHECK''_EXIT=$?")
        vm.expect(r"CHECK_EXIT=(\d+)", timeout=300)
        code = int(vm.match.group(1))
        report = vm.before.decode(errors="replace").replace("\r", "")
        print(report.strip())
        (WORK / "logs" / "check-report.txt").write_text(report)
        if code != 0:
            problems.extend(re.findall(r"^FAIL  (.*)$", report, re.M) or [f"ulmaria-check exited with {code}"])
        # UEFI: with a TPM chip the installer must have switched Secure Boot on; without
        # one it must have left it off (GRUB could not start otherwise).
        if firmware == "uefi":
            enforcing = "PASS  Secure Boot is on, with this computer's own keys" in report
            if tpm and not enforcing:
                problems.append("Secure Boot is not enforcing although the VM has a TPM chip")
            if not tpm and "WARN  Secure Boot is off" not in report:
                problems.append("expected Secure Boot to be left off on a VM without a TPM chip")
        # Context for whoever reads the logs after a failure.
        vm.sendline(f"echo '{PASSWORD}' | sudo -S -p '' sh -c 'cat /proc/cmdline; sbctl verify; systemctl --failed --no-pager; "
                    "journalctl -b -p warning --no-pager | tail -n 150'; echo DIAG''_DONE")
        vm.expect("DIAG_DONE", timeout=120)
        vm.sendline(f"echo '{PASSWORD}' | sudo -S -p '' poweroff")
        vm.expect(pexpect.EOF, timeout=120)
    except (pexpect.TIMEOUT, pexpect.EOF) as error:
        tail = (vm.before or b"")[-3000:].decode(errors="replace")
        problems.append(f"the system did not get that far ({type(error).__name__}); the console last showed:\n{tail}")
    except RuntimeError:
        pass
    finally:
        vm.close(force=True)
        log.close()

    print()
    if problems:
        print(f"{len(problems)} PROBLEM(S):")
        for problem in problems:
            print(f"  - {problem}")
        sys.exit(1)
    print("All checks passed.")


if __name__ == "__main__":
    main()
