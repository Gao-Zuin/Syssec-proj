#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

ko=${1:-sources/nest-mali-driver/bifrost/r25p0/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
out=${2:-build/mali-initramfs.cpio.gz}
poc=${3:-${POC_BIN:-}}
root=${INITRAMFS_ROOT:-build/initramfs-mali}
poc_args=${POC_ARGS:-}
poweroff_after_poc=${POWEROFF_AFTER_POC:-0}
mali_module_params=${MALI_MODULE_PARAMS:-}

if [[ ! -f "$ko" ]]; then
  echo "missing Mali module: $ko" >&2
  exit 2
fi

rm -rf "$root" "$out"
mkdir -p "$root"/{bin,sbin,proc,sys,dev,tmp,lib/modules}

cp /bin/busybox "$root/bin/busybox"
cp "$ko" "$root/lib/modules/mali_kbase.ko"
if [[ -n "$poc" ]]; then
  if [[ ! -f "$poc" ]]; then
    echo "missing PoC binary: $poc" >&2
    exit 2
  fi
  mkdir -p "$root/poc"
  cp "$poc" "$root/poc/$(basename "$poc")"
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
POC_ARGS="__POC_ARGS__"
POWEROFF_AFTER_POC="__POWEROFF_AFTER_POC__"
MALI_MODULE_PARAMS="__MALI_MODULE_PARAMS__"

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

echo "[init] kernel: $(cat /proc/version)"
echo "[init] loading Mali no-Mali module"
insmod /lib/modules/mali_kbase.ko no_mali_gpu=tMIx ${MALI_MODULE_PARAMS:-}
status=$?
echo "[init] insmod status: ${status}"

echo "[init] loaded modules:"
cat /proc/modules

echo "[init] Mali device nodes:"
ls -l /dev/mali* 2>/dev/null || echo "[init] no /dev/mali* node"

if [ -x /poc/cve-2022-38181-trigger ]; then
	echo "[init] running CVE-2022-38181 ioctl trigger"
	/poc/cve-2022-38181-trigger ${POC_ARGS:-}
	echo "[init] PoC status: $?"
fi

if [ -x /poc/cve-2021-28663-lab ]; then
	echo "[init] running CVE-2021-28663 lab trigger"
	/poc/cve-2021-28663-lab ${POC_ARGS:-}
	echo "[init] PoC status: $?"
fi

echo "[init] recent Mali dmesg:"
dmesg | tail -n 80

if [ "${POWEROFF_AFTER_POC:-0}" = "1" ]; then
	echo "[init] poweroff requested"
	poweroff -f
fi

echo "[init] dropping to shell"
exec /bin/sh
INIT
sed -i \
  -e "s#__POC_ARGS__#${poc_args}#g" \
  -e "s#__POWEROFF_AFTER_POC__#${poweroff_after_poc}#g" \
  -e "s#__MALI_MODULE_PARAMS__#${mali_module_params}#g" \
  "$root/init"
chmod +x "$root/init"

mkdir -p "$(dirname "$out")"
(cd "$root" && find . -print0 | cpio --null -ov --format=newc | gzip -9 > "../../$out")

echo "[+] initramfs: $out"
