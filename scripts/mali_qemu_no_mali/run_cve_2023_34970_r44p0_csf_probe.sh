#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

family=${MALI_FAMILY:-valhall}
release=${MALI_RELEASE:-r44p0}
kdir=${KDIR:-build/linux-5.10-kasan}
kernel_image=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
mali_ko=${MALI_KO:-sources/nest-mali-driver/$family/$release/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
poc_src=${POC_SRC:-pocs/CVE-2023-34970/cve_2023_34970_csf_probe.c}
poc_bin=${POC_BIN:-build/cve-2023-34970-csf-probe}
initrd=${INITRD:-build/cve-2023-34970-$family-$release-csf.cpio.gz}
root=${INITRAMFS_ROOT:-build/initramfs-cve-2023-34970-$family-$release-csf}
log=${QEMU_LOG:-logs/cve-2023-34970/$family-$release-csf/qemu-cve-2023-34970-$family-$release-csf.log}
iterations=${POC_ITERATIONS:-4}
workers=${POC_WORKERS:-1}
stress=${POC_STRESS:-pending}
jit_batch=${POC_JIT_BATCH:-31}
race_delay_us=${POC_RACE_DELAY_US:-100}
pending_allocs=${POC_PENDING_ALLOCS:-1}
qemu_timeout=${QEMU_TIMEOUT:-160s}
rebuild_driver=${REBUILD_DRIVER:-1}
pre_probe_sleep=${PRE_PROBE_SLEEP:-0}
post_probe_sleep=${POST_PROBE_SLEEP:-2}
mali_module_params=${MALI_MODULE_PARAMS:-}

mkdir -p build "$(dirname "$initrd")" "$(dirname "$log")"

# CVE-2023-34970 is a CSF-era issue, so this runner builds/loads the selected
# valhall no-Mali module with CONFIG_MALI_CSF_SUPPORT enabled.
if [[ "$rebuild_driver" == "1" || ! -f "$mali_ko" ]]; then
  KDIR="$kdir" MALI_CSF_SUPPORT=y \
    scripts/mali_qemu_no_mali/build_mali_no_mali_module.sh "$family" "$release"
fi

# Build a static userspace probe against the exact CSF UAPI headers from the
# selected driver tree. The probe itself contains only public ioctl calls.
uapi_dir="sources/nest-mali-driver/$family/$release/kernel/include/uapi"
gcc -O2 -g -static -pthread -DMALI_USE_CSF=1 \
  -I"$uapi_dir" \
  -I"$uapi_dir/gpu/arm/midgard" \
  "$poc_src" -o "$poc_bin"

# Build a minimal initramfs that loads mali_kbase.ko and runs the CSF probe.
rm -rf "$root" "$initrd"
mkdir -p "$root"/{bin,sbin,proc,sys,dev,tmp,lib/modules,poc}

cp /bin/busybox "$root/bin/busybox"
cp "$mali_ko" "$root/lib/modules/mali_kbase.ko"
cp "$poc_bin" "$root/poc/cve-2023-34970-csf-probe"

ln -sf busybox "$root/bin/sh"
for applet in mount cat ls dmesg echo tail sleep; do
  ln -sf busybox "$root/bin/$applet"
done
for applet in insmod lsmod poweroff; do
  ln -sf ../bin/busybox "$root/sbin/$applet"
done

mknod -m 600 "$root/dev/console" c 5 1 2>/dev/null || true
mknod -m 666 "$root/dev/null" c 1 3 2>/dev/null || true

# The init script keeps the trigger outside the driver: it loads the module,
# executes the userspace CSF/KCPU probe, prints relevant kernel evidence, then
# powers off QEMU.
cat > "$root/init" <<INIT
#!/bin/sh

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "[init] kernel: \$(cat /proc/version)"
echo "[init] loading Mali $release CSF no-Mali module"
insmod /lib/modules/mali_kbase.ko no_mali_gpu=tMIx $mali_module_params
echo "[init] mali insmod status: \$?"
ls -l /dev/mali* 2>/dev/null || true
echo "[init] mali_kbase module sections:"
for sec in .text .text.unlikely .text.exit .text.startup .init.text .rodata .rodata.str1.1 .rodata.str1.8 .data .bss; do
  if [ -r "/sys/module/mali_kbase/sections/\$sec" ]; then
    echo "[init] section \$sec=\$(cat /sys/module/mali_kbase/sections/\$sec)"
  fi
done

if [ "$pre_probe_sleep" -gt 0 ]; then
  echo "[init] pre-probe sleep $pre_probe_sleep seconds for gdb attach"
  sleep "$pre_probe_sleep"
fi

echo "[init] running CVE-2023-34970 CSF/KCPU UAPI probe"
/poc/cve-2023-34970-csf-probe "$iterations" "$workers" "$stress" "$jit_batch" "$race_delay_us" "$pending_allocs"
echo "[init] CSF probe status: \$?"

# Leave a short observation window after userspace exits so delayed workqueue
# or KASAN reports caused by context teardown are captured in the same log.
sleep "$post_probe_sleep"

echo "[init] recent Mali/KASAN dmesg:"
dmesg | tail -n 260

echo "[init] poweroff requested"
poweroff -f
INIT
chmod +x "$root/init"

# Pack only the kernel module and external probe required for this reproduction.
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
echo "[summary] race_delay_us: $race_delay_us"
echo "[summary] pending_allocs: $pending_allocs"
# Summarize path coverage, KASAN reports, and WARN_ON evidence from the
# CSF/KCPU teardown path. The WARN_ON at kbase_kcpu_jit_allocate_finish()
# is useful because it shows a real pending queue reaching finish while its
# blocked list state is still set.
rg -n "34970-csf|34970-r37-csf|Kernel DDK version|Using Dummy Model|Probed as mali0|CSF probe status|BUG: KASAN|slab-use-after-free|use-after-free|WARNING: CPU|kbase_kcpu_jit_allocate_finish|kcpu worker|kcpu delete|kcpu drain jit alloc|kcpu jit finish|Sync memory .*already freed|Oops|panic" "$log" || true
