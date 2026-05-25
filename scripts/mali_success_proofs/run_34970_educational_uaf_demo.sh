#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

mode=${1:-safe}
case "$mode" in
  safe)
    enable_vuln_demo=0
    default_log=logs/controlled/34970-educational-uaf/qemu-34970-educational-uaf-safe.log
    ;;
  vuln|vulnerable)
    enable_vuln_demo=1
    default_log=logs/controlled/34970-educational-uaf/qemu-34970-educational-uaf-vuln.log
    ;;
  *)
    echo "usage: $0 [safe|vuln]" >&2
    exit 2
    ;;
esac

kdir=${KDIR:-build/linux-5.10-kasan}
kernel_image=${KERNEL_IMAGE:-build/linux-5.10-kasan/arch/x86/boot/bzImage}
demo_dir=${DEMO_DIR:-pocs/CVE-2023-34970/educational_uaf_demo}
demo_ko=${DEMO_KO:-$demo_dir/educational_uaf_demo.ko}
initrd=${INITRD:-build/34970-educational-uaf-$mode.cpio.gz}
root=${INITRAMFS_ROOT:-build/initramfs-34970-educational-uaf-$mode}
log=${QEMU_LOG:-$default_log}
qemu_timeout=${QEMU_TIMEOUT:-120s}
worker_delay_ms=${WORKER_DELAY_MS:-100}
post_free_wait_ms=${POST_FREE_WAIT_MS:-400}

mkdir -p "$(dirname "$initrd")" "$(dirname "$log")"

make -C "$kdir" M="$PWD/$demo_dir" modules

rm -rf "$root" "$initrd"
mkdir -p "$root"/{bin,sbin,proc,sys,dev,tmp,lib/modules}

cp /bin/busybox "$root/bin/busybox"
cp "$demo_ko" "$root/lib/modules/educational_uaf_demo.ko"

ln -sf busybox "$root/bin/sh"
for applet in mount cat dmesg echo tail sleep; do
  ln -sf busybox "$root/bin/$applet"
done
for applet in insmod lsmod poweroff; do
  ln -sf ../bin/busybox "$root/sbin/$applet"
done

mknod -m 600 "$root/dev/console" c 5 1 2>/dev/null || true
mknod -m 666 "$root/dev/null" c 1 3 2>/dev/null || true

sed \
  -e "s/@ENABLE_VULN_DEMO@/$enable_vuln_demo/g" \
  -e "s/@WORKER_DELAY_MS@/$worker_delay_ms/g" \
  -e "s/@POST_FREE_WAIT_MS@/$post_free_wait_ms/g" \
  > "$root/init" <<'INIT'
#!/bin/sh

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "[init] kernel: $(cat /proc/version)"
echo "[init] loading educational UAF demo"
insmod /lib/modules/educational_uaf_demo.ko enable_vuln_demo=@ENABLE_VULN_DEMO@ worker_delay_ms=@WORKER_DELAY_MS@ post_free_wait_ms=@POST_FREE_WAIT_MS@
echo "[init] demo insmod status: $?"

echo "[init] recent demo/KASAN dmesg:"
dmesg | tail -n 260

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
  QEMU_MEM="${QEMU_MEM:-1024M}" \
  QEMU_APPEND="${QEMU_APPEND:-kasan_multi_shot slub_debug=FZPU page_owner=on}" \
  scripts/mali_qemu_no_mali/run_qemu_mali_no_mali.sh || status=$?

if [[ "$status" -ne 0 && "$status" -ne 124 ]]; then
  exit "$status"
fi

echo "[summary] mode: $mode"
echo "[summary] log: $log"
rg -n "34970-edu-uaf|BUG: KASAN|slab-use-after-free|use-after-free|demo insmod status|Oops|panic" "$log" || true
