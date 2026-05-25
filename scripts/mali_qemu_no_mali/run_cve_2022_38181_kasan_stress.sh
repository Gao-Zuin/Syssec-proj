#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

export KERNEL_IMAGE=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
export QEMU_MEM=${QEMU_MEM:-2048M}
export QEMU_APPEND=${QEMU_APPEND:-"kasan_multi_shot slub_debug=FZPU page_owner=on"}
export MALI_KO=${MALI_KO:-sources/nest-mali-driver/bifrost/r32p1/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
export INITRD=${INITRD:-build/mali-initramfs-38181-r32p1-kasan-stress.cpio.gz}
export QEMU_LOG=${QEMU_LOG:-logs/cve-2022-38181/r32p1/qemu-cve-2022-38181-r32p1-kasan-stress.log}
export QEMU_TIMEOUT=${QEMU_TIMEOUT:-180s}
export POC_ARGS=${POC_ARGS:-"256 768"}
export POWEROFF_AFTER_POC=${POWEROFF_AFTER_POC:-1}

scripts/mali_qemu_no_mali/run_cve_2022_38181.sh
scripts/mali_qemu_no_mali/summarize_38181_evidence.sh "$QEMU_LOG"
