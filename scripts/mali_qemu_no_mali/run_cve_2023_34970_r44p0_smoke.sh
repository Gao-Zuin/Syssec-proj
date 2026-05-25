#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

family=${MALI_FAMILY:-bifrost}
release=${MALI_RELEASE:-r44p0}
kdir=${KDIR:-build/linux-5.10-kasan}
ko=${MALI_KO:-sources/nest-mali-driver/$family/$release/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
initrd=${INITRD:-build/mali-initramfs-$family-$release-kasan.cpio.gz}
log=${QEMU_LOG:-logs/smoke/qemu-$family-$release-no-mali-smoke.log}
qemu_timeout=${QEMU_TIMEOUT:-90s}

export KERNEL_IMAGE=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
export QEMU_MEM=${QEMU_MEM:-2048M}
export QEMU_APPEND=${QEMU_APPEND:-"kasan_multi_shot slub_debug=FZPU page_owner=on"}
export POWEROFF_AFTER_POC=${POWEROFF_AFTER_POC:-1}

if [[ ! -f "$ko" ]]; then
  KDIR="$kdir" scripts/mali_qemu_no_mali/build_mali_no_mali_module.sh "$family" "$release"
fi

mkdir -p "$(dirname "$initrd")" "$(dirname "$log")"

scripts/mali_qemu_no_mali/package_mali_initramfs.sh "$ko" "$initrd"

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

echo "[evidence] family: $family"
echo "[evidence] release: $release"
echo "[evidence] ko: $ko"
echo "[evidence] log: $log"
rg -n 'Kernel DDK version|Using Dummy Model|NO_MALI: reset|Probed as mali0|/dev/mali0|Unknown symbol|insmod status|Oops|panic|BUG: KASAN' "$log" || true
