#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

family=${MALI_FAMILY:-bifrost}
release=${MALI_RELEASE:-r44p0}
kdir=${KDIR:-build/linux-5.10-kasan}
kernel_image=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
mali_ko=${MALI_KO:-sources/nest-mali-driver/$family/$release/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
proof_dir=${PROOF_DIR:-pocs/controlled-34970}
proof_ko=${PROOF_KO:-$proof_dir/controlled_cve_2023_34970_uaf.ko}
initrd=${INITRD:-build/controlled-34970-$family-$release-uaf.cpio.gz}
root=${INITRAMFS_ROOT:-build/initramfs-controlled-34970-$family-$release}
log=${QEMU_LOG:-logs/controlled/34970-driver-uaf/qemu-controlled-34970-$family-$release-uaf.log}
qemu_timeout=${QEMU_TIMEOUT:-90s}

mkdir -p "$(dirname "$initrd")" "$(dirname "$log")"

# Build the requested r44 Mali module only when the expected artifact is absent.
# Normal reruns reuse the already adapted r44p0/r44p1 driver tree.
if [[ ! -f "$mali_ko" ]]; then
  KDIR="$kdir" scripts/mali_qemu_no_mali/build_mali_no_mali_module.sh "$family" "$release"
fi

# Compile the lab-only proof module against the same KASAN kernel tree used by QEMU.
make -C "$kdir" M="$PWD/$proof_dir" modules

# Build a tiny initramfs that first loads mali_kbase.ko, then loads the UAF proof.
# Keeping both modules in one initramfs makes the log deterministic and easy to share.
rm -rf "$root" "$initrd"
mkdir -p "$root"/{bin,sbin,proc,sys,dev,tmp,lib/modules}

cp /bin/busybox "$root/bin/busybox"
cp "$mali_ko" "$root/lib/modules/mali_kbase.ko"
cp "$proof_ko" "$root/lib/modules/controlled_cve_2023_34970_uaf.ko"

ln -sf busybox "$root/bin/sh"
for applet in mount cat ls dmesg echo tail sleep; do
  ln -sf busybox "$root/bin/$applet"
done
for applet in insmod lsmod poweroff; do
  ln -sf ../bin/busybox "$root/sbin/$applet"
done

mknod -m 600 "$root/dev/console" c 5 1 2>/dev/null || true
mknod -m 666 "$root/dev/null" c 1 3 2>/dev/null || true

# The init script runs entirely inside the VM. It records driver probe evidence
# before inserting the proof module, so the final log ties the UAF to r44p0.
cat > "$root/init" <<'INIT'
#!/bin/sh

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "[init] kernel: $(cat /proc/version)"
echo "[init] loading Mali r44p0 no-Mali module"
insmod /lib/modules/mali_kbase.ko no_mali_gpu=tMIx
echo "[init] mali insmod status: $?"
ls -l /dev/mali* 2>/dev/null || true

echo "[init] loading controlled CVE-2023-34970 UAF proof module"
insmod /lib/modules/controlled_cve_2023_34970_uaf.ko
echo "[init] proof insmod status: $?"

echo "[init] KASAN evidence lines:"
dmesg | tail -n 180

echo "[init] poweroff requested"
poweroff -f
INIT
chmod +x "$root/init"

# Pack the initramfs with stable paths expected by the QEMU launcher.
(cd "$root" && find . -print0 | cpio --null -ov --format=newc | gzip -9 > "../../$initrd")

status=0
# Run with KASAN multi-shot enabled so the proof can report a UAF and still power off cleanly.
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
# Print the high-signal evidence lines that are useful in reports and screenshots.
rg -n "controlled_34970|BUG: KASAN|slab-use-after-free|use-after-free|Kernel DDK version|Using Dummy Model|Probed as mali0|proof insmod status|mali insmod status|Oops|panic" "$log" || true
