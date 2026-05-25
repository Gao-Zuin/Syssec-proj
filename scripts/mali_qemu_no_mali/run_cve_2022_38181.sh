#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

ko=${MALI_KO:-sources/nest-mali-driver/bifrost/r25p0/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
poc_src=${POC_SRC:-pocs/CVE-2022-38181/cve_2022_38181_trigger.c}
poc_bin=${POC_BIN:-build/cve-2022-38181-trigger}
initrd=${INITRD:-build/mali-initramfs-38181.cpio.gz}
log=${QEMU_LOG:-logs/cve-2022-38181/r32p1/qemu-cve-2022-38181-trigger.log}
qemu_timeout=${QEMU_TIMEOUT:-45s}

mkdir -p "$(dirname "$poc_bin")" "$(dirname "$initrd")" "$(dirname "$log")"

gcc -Wall -Wextra -O0 -g -static -pthread "$poc_src" -o "$poc_bin"

scripts/mali_qemu_no_mali/package_mali_initramfs.sh "$ko" "$initrd" "$poc_bin"

if [[ "$qemu_timeout" == "0" ]]; then
  INITRD="$initrd" QEMU_LOG="$log" scripts/mali_qemu_no_mali/run_qemu_mali_no_mali.sh
else
  status=0
  timeout "$qemu_timeout" env INITRD="$initrd" QEMU_LOG="$log" \
    scripts/mali_qemu_no_mali/run_qemu_mali_no_mali.sh || status=$?
  if [[ "$status" -ne 0 && "$status" -ne 124 ]]; then
    exit "$status"
  fi
fi
