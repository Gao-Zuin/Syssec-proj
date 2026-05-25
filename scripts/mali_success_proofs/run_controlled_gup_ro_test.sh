#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

kdir=${KDIR:-build/linux-5.10-kasan}
kernel=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
mali_ko=${MALI_KO:-sources/nest-mali-driver/bifrost/r25p0/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
proof_dir=pocs/controlled-gup
proof_ko=$proof_dir/controlled_gup_ro.ko
user_bin=build/controlled-gup-ro-user
initrd=${INITRD:-build/controlled-gup-ro-initramfs.cpio.gz}
root=${INITRAMFS_ROOT:-build/initramfs-controlled-gup-ro}
log=${QEMU_LOG:-logs/controlled/gup/controlled-gup-ro-kasan.log}
qemu_timeout=${QEMU_TIMEOUT:-90s}

if [[ ! -d "$kdir" ]]; then
  echo "missing kernel build dir: $kdir" >&2
  exit 2
fi

if [[ ! -f "$kernel" ]]; then
  echo "missing kernel image: $kernel" >&2
  exit 2
fi

mkdir -p build "$(dirname "$log")"
make -C "$kdir" M="$PWD/$proof_dir" modules
gcc -Wall -Wextra -O0 -g -static "$proof_dir/controlled_gup_ro_user.c" -o "$user_bin"

rm -rf "$root" "$initrd"
mkdir -p "$root"/{bin,sbin,proc,sys,dev,tmp,lib/modules,poc}
cp /bin/busybox "$root/bin/busybox"
cp "$proof_ko" "$root/lib/modules/controlled_gup_ro.ko"
cp "$user_bin" "$root/poc/controlled-gup-ro-user"
if [[ -f "$mali_ko" ]]; then
  cp "$mali_ko" "$root/lib/modules/mali_kbase.ko"
fi

ln -sf busybox "$root/bin/sh"
for applet in mount cat ls dmesg sleep echo tail; do
  ln -sf busybox "$root/bin/$applet"
done
for applet in insmod lsmod poweroff; do
  ln -sf ../bin/busybox "$root/sbin/$applet"
done

mknod -m 600 "$root/dev/console" c 5 1 2>/dev/null || true
mknod -m 666 "$root/dev/null" c 1 3 2>/dev/null || true

cat > "$root/init" <<'INIT'
#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "[init] kernel: $(cat /proc/version)"

if [ -f /lib/modules/mali_kbase.ko ]; then
	echo "[init] loading Mali r25p0 no-Mali module for environment context"
	insmod /lib/modules/mali_kbase.ko no_mali_gpu=tMIx
	echo "[init] mali insmod status: $?"
	ls -l /dev/mali* 2>/dev/null || true
fi

echo "[init] loading controlled GUP permission module"
insmod /lib/modules/controlled_gup_ro.ko
echo "[init] controlled_gup_ro insmod status: $?"
ls -l /dev/controlled_gup_ro 2>/dev/null || true

echo "[init] running controlled GUP userspace test"
/poc/controlled-gup-ro-user
echo "[init] controlled GUP user status: $?"

echo "[init] recent dmesg:"
dmesg | tail -n 80

echo "[init] poweroff requested"
poweroff -f
INIT
chmod +x "$root/init"

mkdir -p "$(dirname "$initrd")"
(cd "$root" && find . -print0 | cpio --null -ov --format=newc | gzip -9 > "../../$initrd")

status=0
timeout "$qemu_timeout" qemu-system-x86_64 \
  -m "${QEMU_MEM:-1024M}" \
  -smp 2 \
  -kernel "$kernel" \
  -initrd "$initrd" \
  -append "console=ttyS0 nokaslr panic=-1 ${QEMU_APPEND:-kasan_multi_shot slub_debug=FZPU page_owner=on}" \
  -nographic \
  -no-reboot \
  2>&1 | tee "$log" || status=$?

if [[ "$status" -ne 0 && "$status" -ne 124 ]]; then
  exit "$status"
fi

echo "[evidence] log: $log"
rg -n "controlled_gup_ro|controlled-gup|read_pin|write_pin|PASS|FAIL|Kernel DDK version|Probed as mali0|BUG: KASAN|Oops|panic" "$log" || true
