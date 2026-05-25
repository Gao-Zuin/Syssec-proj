#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

ko=${MALI_KO:-sources/nest-mali-driver/bifrost/r25p0/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
poc_src=${POC_SRC:-pocs/CVE-2021-28663/cve_2021_28663_lab.c}
poc_bin=${POC_BIN:-build/cve-2021-28663-lab}
initrd=${INITRD:-build/mali-initramfs-28663-r25p0-kasan.cpio.gz}
log=${QEMU_LOG:-logs/cve-2021-28663/r25p0/qemu-cve-2021-28663-r25p0-kasan.log}
qemu_timeout=${QEMU_TIMEOUT:-180s}

export KERNEL_IMAGE=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
export QEMU_MEM=${QEMU_MEM:-2048M}
export QEMU_APPEND=${QEMU_APPEND:-"kasan_multi_shot slub_debug=FZPU page_owner=on"}
export POC_ARGS=${POC_ARGS:-"64 64 20"}
export POWEROFF_AFTER_POC=${POWEROFF_AFTER_POC:-1}

if [[ ! -f "$ko" ]]; then
  KDIR=${KDIR:-build/linux-5.10-kasan} \
    scripts/mali_qemu_no_mali/build_mali_no_mali_module.sh bifrost r25p0
fi

mkdir -p "$(dirname "$poc_bin")" "$(dirname "$initrd")" "$(dirname "$log")"

gcc -Wall -Wextra -O0 -g -static "$poc_src" -o "$poc_bin"

scripts/mali_qemu_no_mali/package_mali_initramfs.sh "$ko" "$initrd" "$poc_bin"

status=0
if [[ "$qemu_timeout" == "0" ]]; then
  INITRD="$initrd" QEMU_LOG="$log" scripts/mali_qemu_no_mali/run_qemu_mali_no_mali.sh || status=$?
else
  timeout "$qemu_timeout" env INITRD="$initrd" QEMU_LOG="$log" \
    scripts/mali_qemu_no_mali/run_qemu_mali_no_mali.sh || status=$?
fi

if [[ "$status" -ne 0 && "$status" -ne 124 ]]; then
  exit "$status"
fi

echo "[evidence] log: $log"
rg -n 'Kernel DDK version|Probed as mali0|28663|BUG: KASAN|slab-use-after-free|use-after-free|Oops|panic' "$log" || true
