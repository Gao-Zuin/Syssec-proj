#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

kdir=${KDIR:-/root/MaliGPU/build/linux-5.10-kasan}
kernel_image=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
mali_ko=${MALI_KO:-sources/nest-mali-driver/bifrost/r25p0/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
proof_dir=${PROOF_DIR:-pocs/controlled-kasan}
proof_ko=${PROOF_KO:-$proof_dir/controlled_mali_uaf_kasan.ko}
initrd=${INITRD:-build/controlled-kasan-uaf.cpio.gz}
root=${INITRAMFS_ROOT:-build/initramfs-controlled-kasan}
log=${QEMU_LOG:-logs/controlled/kasan/qemu-controlled-kasan-uaf.log}
qemu_timeout=${QEMU_TIMEOUT:-90s}

mkdir -p "$(dirname "$initrd")" "$(dirname "$log")"

make -C "$kdir" M="$PWD/$proof_dir" modules

rm -rf "$root" "$initrd"
mkdir -p "$root"/{bin,sbin,proc,sys,dev,tmp,lib/modules}

cp /bin/busybox "$root/bin/busybox"
cp "$mali_ko" "$root/lib/modules/mali_kbase.ko"
cp "$proof_ko" "$root/lib/modules/controlled_mali_uaf_kasan.ko"

ln -sf busybox "$root/bin/sh"
for applet in mount cat ls dmesg echo tail sleep; do
  ln -sf busybox "$root/bin/$applet"
done
for applet in insmod lsmod poweroff; do
  ln -sf ../bin/busybox "$root/sbin/$applet"
done

mknod -m 600 "$root/dev/console" c 5 1
mknod -m 666 "$root/dev/null" c 1 3

cat > "$root/init" <<'INIT'
#!/bin/sh

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "[init] kernel: $(cat /proc/version)"
echo "[init] loading Mali r25p0 no-Mali module first"
insmod /lib/modules/mali_kbase.ko no_mali_gpu=tMIx
echo "[init] mali insmod status: $?"
ls -l /dev/mali* 2>/dev/null || true

echo "[init] loading controlled KASAN UAF proof module"
insmod /lib/modules/controlled_mali_uaf_kasan.ko
echo "[init] proof insmod status: $?"

echo "[init] KASAN evidence lines:"
dmesg | tail -n 160

echo "[init] poweroff requested"
poweroff -f
INIT
chmod +x "$root/init"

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
rg -n "controlled_mali_uaf|BUG: KASAN|slab-use-after-free|use-after-free|Kernel DDK version|Probed as mali0|proof insmod status|mali insmod status" "$log" || true
