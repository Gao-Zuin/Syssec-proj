#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

family=${1:-bifrost}
release=${2:-r25p0}
kdir=${KDIR:-${3:-build/linux-5.10-kasan}}
kdir=$(readlink -f "$kdir")
platform=${MALI_PLATFORM:-${4:-vexpress}}
csf_support=${MALI_CSF_SUPPORT:-n}

driver_dir="sources/nest-mali-driver/$family/$release/kernel/drivers/gpu/arm/midgard"
log="logs/build/build-mali-${family}-${release}-no-mali-${platform}-module.log"

if [[ ! -d "$driver_dir" ]]; then
  echo "missing driver dir: $driver_dir" >&2
  exit 2
fi

if [[ ! -d "$kdir" ]]; then
  echo "missing KDIR: $kdir" >&2
  echo "Set KDIR=/path/to/prepared/linux/tree or pass it as the third argument." >&2
  exit 2
fi

mkdir -p "$(dirname "$log")"
echo "[*] driver: $driver_dir"
echo "[*] KDIR:   $kdir"
echo "[*] platform: $platform"
echo "[*] CSF:      $csf_support"
echo "[*] log:    $log"

set +e
make -C "$driver_dir" \
  KDIR="$kdir" \
  CONFIG_MALI_MIDGARD=m \
  CONFIG_MALI_EXPERT=y \
  CONFIG_MALI_NO_MALI=y \
  CONFIG_MALI_PLATFORM_NAME="\"$platform\"" \
  CONFIG_MALI_CSF_SUPPORT="$csf_support" \
  CONFIG_MALI_GATOR_SUPPORT=n \
  CONFIG_MALI_DEVFREQ=n \
  CONFIG_MALI_DMA_FENCE=n \
  CONFIG_MALI_DEBUG=n \
  SCONS_CFLAGS="-DCONFIG_MALI_NO_MALI=1 -DCONFIG_MALI_LOW_MEM=0 ${SCONS_CFLAGS:-}" \
  -j"$(nproc)" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
set -e

if [[ $status -eq 0 ]]; then
  ko=$(find "$driver_dir" -maxdepth 1 -name 'mali_kbase.ko' -print -quit)
  echo "[+] built: $ko"
else
  echo "[!] build failed with status $status"
  echo "    See $log"
  echo "    Note: r37p0/r44p0 do not build cleanly against Ubuntu 6.8 headers;"
  echo "    use a matching 5.10/6.1 kernel tree for the QEMU module route."
fi

exit "$status"
