# shellcheck shell=bash
# Shared by install-in-vm.sh and boot-and-check.py (through `bash -c`): the QEMU options for
# one firmware type. For UEFI, vars.fd in the current directory holds the firmware's
# variables (boot entries, Secure Boot keys) and is kept between the install and the boot.
qemu_args() {
  local firmware=$1 accel=tcg cpu=max code vars
  if [[ -w /dev/kvm ]]; then accel=kvm cpu=host; fi
  QEMU_ARGS=(-machine "q35,accel=$accel,smm=on" -cpu "$cpu" -smp "$(nproc)")
  if [[ $firmware == uefi ]]; then
    for code in /usr/share/OVMF/OVMF_CODE_4M.secboot.fd /usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd; do
      [[ -f $code ]] && break
    done
    for vars in /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/edk2/x64/OVMF_VARS.4m.fd; do
      [[ -f $vars ]] && break
    done
    [[ -f $code && -f $vars ]] || { echo "OVMF firmware with Secure Boot support not found" >&2; return 1; }
    [[ -f vars.fd ]] || cp "$vars" vars.fd
    QEMU_ARGS+=(-global "driver=cfi.pflash01,property=secure,value=on"
                -drive "if=pflash,format=raw,unit=0,readonly=on,file=$code"
                -drive "if=pflash,format=raw,unit=1,file=vars.fd")
  fi
}
