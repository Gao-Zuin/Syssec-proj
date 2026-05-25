#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

kdir=${KDIR:-build/linux-5.10-kasan}
kernel_image=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
mali_ko=${MALI_KO:-sources/nest-mali-driver/valhall/r44p0/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
proof_dir=${PROOF_DIR:-pocs/controlled-34970-shaped-cred}
proof_ko=${PROOF_KO:-$proof_dir/controlled_34970_shaped_cred.ko}
initrd=${INITRD:-build/controlled-34970-shaped-cred.cpio.gz}
root=${INITRAMFS_ROOT:-build/initramfs-controlled-34970-shaped-cred}
log=${QEMU_LOG:-logs/controlled/34970-shaped/qemu-controlled-34970-shaped-fake-cred.log}
qemu_timeout=${QEMU_TIMEOUT:-120s}

mkdir -p "$(dirname "$initrd")" "$(dirname "$log")"

# Build the lab-only module against the same KASAN kernel used by the Mali
# driver runs, so the stale owner_queue access is caught by kernel KASAN.
make -C "$kdir" M="$PWD/$proof_dir" modules

rm -rf "$root" "$initrd"
mkdir -p "$root"/{bin,sbin,proc,sys,dev,tmp,lib/modules}

cp /bin/busybox "$root/bin/busybox"
cp "$mali_ko" "$root/lib/modules/mali_kbase.ko"
cp "$proof_ko" "$root/lib/modules/controlled_34970_shaped_cred.ko"

ln -sf busybox "$root/bin/sh"
for applet in mount cat ls dmesg echo tail sleep; do
  ln -sf busybox "$root/bin/$applet"
done
for applet in insmod lsmod poweroff; do
  ln -sf ../bin/busybox "$root/sbin/$applet"
done

mknod -m 600 "$root/dev/console" c 5 1 2>/dev/null || true
mknod -m 666 "$root/dev/null" c 1 3 2>/dev/null || true

# The init script loads the real r44p0 no-Mali module first for environment
# continuity, then loads the controlled 34970-shaped fake cred module.
cat > "$root/init" <<'INIT'
#!/bin/sh

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "[init] kernel: $(cat /proc/version)"
echo "[init] loading Mali r44p0 CSF no-Mali module first"
insmod /lib/modules/mali_kbase.ko no_mali_gpu=tMIx
echo "[init] mali insmod status: $?"
ls -l /dev/mali* 2>/dev/null || true

echo "[init] loading 34970-shaped fake cred demo module"
insmod /lib/modules/controlled_34970_shaped_cred.ko
echo "[init] proof insmod status: $?"

echo "[init] recent demo/KASAN dmesg:"
dmesg | tail -n 220

echo "[init] poweroff requested"
poweroff -f
INIT
chmod +x "$root/init"

# Pack the minimal initramfs needed for this single demo run.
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

echo "[summary] log: $log"
# Show both the 34970-shaped lifecycle stages and the KASAN UAF evidence.
rg -n "34970-shaped-demo|BUG: KASAN|slab-use-after-free|use-after-free|Kernel DDK version|Probed as mali0|proof insmod status|mali insmod status" "$log" || true
