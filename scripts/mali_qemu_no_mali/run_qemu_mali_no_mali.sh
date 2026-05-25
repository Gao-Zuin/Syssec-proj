#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

kernel=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
initrd=${INITRD:-build/mali-initramfs.cpio.gz}
log=${QEMU_LOG:-logs/smoke/qemu-mali-r25p0-insmod.log}
mem=${QEMU_MEM:-1024M}
smp=${QEMU_SMP:-2}
append=${QEMU_APPEND:-}
gdb=${QEMU_GDB:-0}
gdb_port=${QEMU_GDB_PORT:-1234}
gdb_wait=${QEMU_GDB_WAIT:-1}

if [[ ! -f "$kernel" ]]; then
  echo "missing kernel image: $kernel" >&2
  exit 2
fi

if [[ ! -f "$initrd" ]]; then
  echo "missing initramfs: $initrd" >&2
  echo "Run scripts/mali_qemu_no_mali/package_mali_initramfs.sh first." >&2
  exit 2
fi

mkdir -p "$(dirname "$log")"

qemu_gdb_args=()
if [[ "$gdb" == "1" ]]; then
  if [[ "$gdb_port" == "1234" ]]; then
    qemu_gdb_args=(-s)
  else
    qemu_gdb_args=(-gdb "tcp::$gdb_port")
  fi

  if [[ "$gdb_wait" == "1" ]]; then
    qemu_gdb_args+=(-S)
    echo "[qemu] gdbstub enabled on localhost:$gdb_port; VM is paused before kernel entry"
  else
    echo "[qemu] gdbstub enabled on localhost:$gdb_port; VM starts immediately"
  fi
fi

qemu-system-x86_64 \
  -m "$mem" \
  -smp "$smp" \
  -kernel "$kernel" \
  -initrd "$initrd" \
  -append "console=ttyS0 nokaslr panic=-1 $append" \
  "${qemu_gdb_args[@]}" \
  -nographic \
  -no-reboot \
  2>&1 | tee "$log"
