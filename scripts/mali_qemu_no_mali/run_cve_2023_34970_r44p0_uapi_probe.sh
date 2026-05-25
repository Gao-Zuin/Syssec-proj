#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

family=${MALI_FAMILY:-bifrost}
release=${MALI_RELEASE:-r44p0}
kdir=${KDIR:-build/linux-5.10-kasan}
kernel_image=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
mali_ko=${MALI_KO:-sources/nest-mali-driver/$family/$release/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
poc_src=${POC_SRC:-pocs/CVE-2023-34970/cve_2023_34970_uapi_probe.c}
poc_bin=${POC_BIN:-build/cve-2023-34970-uapi-probe}
initrd=${INITRD:-build/cve-2023-34970-$family-$release-uapi.cpio.gz}
root=${INITRAMFS_ROOT:-build/initramfs-cve-2023-34970-$family-$release-uapi}
log=${QEMU_LOG:-logs/cve-2023-34970/$family-$release-uapi/qemu-cve-2023-34970-$family-$release-uapi.log}
iterations=${POC_ITERATIONS:-32}
workers=${POC_WORKERS:-1}
stress=${POC_STRESS:-basic}
jit_batch=${POC_JIT_BATCH:-31}
qemu_timeout=${QEMU_TIMEOUT:-120s}
rebuild_driver=${REBUILD_DRIVER:-1}
csf_support=${MALI_CSF_SUPPORT:-n}

mkdir -p build "$(dirname "$initrd")" "$(dirname "$log")"

# Build the r44p0 no-Mali driver from the unhooked source tree. MALI_CSF_SUPPORT
# is intentionally configurable so the same harness can verify the current JM
# soft-job path and probe whether a CSF/no-Mali build is available for later
# CVE-2023-34970 convergence work.
if [[ "$rebuild_driver" == "1" || ! -f "$mali_ko" ]]; then
  KDIR="$kdir" MALI_CSF_SUPPORT="$csf_support" \
    scripts/mali_qemu_no_mali/build_mali_no_mali_module.sh "$family" "$release"
fi

# Build a static userspace probe so the initramfs does not need glibc files.
# The include paths point at the selected r44p0 driver UAPI headers, keeping the
# probe ABI synchronized with the exact mali_kbase.ko loaded in QEMU.
# The current probe drives JM soft-job UAPI, so MALI_USE_CSF remains 0 until a
# dedicated CSF/KCPU UAPI probe is added.
uapi_dir="sources/nest-mali-driver/$family/$release/kernel/include/uapi"
gcc -O2 -g -static -pthread -DMALI_USE_CSF=0 \
  -I"$uapi_dir" \
  -I"$uapi_dir/gpu/arm/midgard" \
  "$poc_src" -o "$poc_bin"

# Build an initramfs that loads Mali and runs only the external UAPI probe.
rm -rf "$root" "$initrd"
mkdir -p "$root"/{bin,sbin,proc,sys,dev,tmp,lib/modules,poc}

cp /bin/busybox "$root/bin/busybox"
cp "$mali_ko" "$root/lib/modules/mali_kbase.ko"
cp "$poc_bin" "$root/poc/cve-2023-34970-uapi-probe"

ln -sf busybox "$root/bin/sh"
for applet in mount cat ls dmesg echo tail sleep; do
  ln -sf busybox "$root/bin/$applet"
done
for applet in insmod lsmod poweroff; do
  ln -sf ../bin/busybox "$root/sbin/$applet"
done

mknod -m 600 "$root/dev/console" c 5 1 2>/dev/null || true
mknod -m 666 "$root/dev/null" c 1 3 2>/dev/null || true

# This init script deliberately triggers from userspace through /dev/mali0.
# There is no debugfs write and no test-only driver hook in this path.
cat > "$root/init" <<INIT
#!/bin/sh

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "[init] kernel: \$(cat /proc/version)"
echo "[init] loading Mali r44p0 no-Mali module"
insmod /lib/modules/mali_kbase.ko no_mali_gpu=tMIx
echo "[init] mali insmod status: \$?"
ls -l /dev/mali* 2>/dev/null || true

echo "[init] running CVE-2023-34970 natural UAPI probe"
/poc/cve-2023-34970-uapi-probe "$iterations" "$workers" "$stress" "$jit_batch"
echo "[init] UAPI probe status: \$?"

echo "[init] recent Mali/KASAN dmesg:"
dmesg | tail -n 220

echo "[init] poweroff requested"
poweroff -f
INIT
chmod +x "$root/init"

# Pack the initramfs with only the driver and external probe needed for this run.
(cd "$root" && find . -print0 | cpio --null -ov --format=newc | gzip -9 > "../../$initrd")

status=0
timeout "$qemu_timeout" env \
  KERNEL_IMAGE="$kernel_image" \
  INITRD="$initrd" \
  QEMU_LOG="$log" \
  QEMU_MEM="${QEMU_MEM:-2048M}" \
  QEMU_APPEND="${QEMU_APPEND:-kasan_multi_shot slub_debug=FZPU page_owner=on}" \
  scripts/mali_qemu_no_mali/run_qemu_mali_no_mali.sh || status=$?

if [[ "$status" -ne 0 && "$status" -ne 124 ]]; then
  exit "$status"
fi

echo "[summary] family: $family"
echo "[summary] release: $release"
echo "[summary] log: $log"
# Summarize both successful UAPI coverage and any natural KASAN finding.
rg -n "34970-uapi|Kernel DDK version|Using Dummy Model|Probed as mali0|UAPI probe status|BUG: KASAN|slab-use-after-free|use-after-free|Oops|panic" "$log" || true
