#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

log=${1:-logs/cve-2022-38181/r32p1/qemu-cve-2022-38181-r32p1-kasan-stress.log}

if [[ ! -f "$log" ]]; then
  echo "missing log: $log" >&2
  exit 2
fi

count_or_zero() {
  local pattern=$1
  local count

  count=$(rg -c "$pattern" "$log" || true)
  if [[ -z "$count" ]]; then
    count=0
  fi
  echo "$count"
}

echo "[evidence] log: $log"
echo "[evidence] KASAN initialized: $(count_or_zero 'kasan: KernelAddressSanitizer initialized')"
echo "[evidence] r32p1 driver loaded: $(count_or_zero 'Kernel DDK version r32p1')"
echo "[evidence] /dev/mali0 probed: $(count_or_zero 'Probed as mali0')"
echo "[evidence] JIT_ALLOC events: $(count_or_zero 'JIT_ALLOC id=')"
echo "[evidence] JIT_FREE events: $(count_or_zero 'JIT_FREE  id=')"
echo "[evidence] PoC status 0: $(count_or_zero 'PoC status: 0')"
echo "[evidence] KASAN/UAF reports: $(count_or_zero 'BUG: KASAN|slab-use-after-free|use-after-free')"

echo "[evidence] key lines:"
rg -n \
  'kasan: KernelAddressSanitizer|Kernel DDK version|Probed as mali0|CVE-2022-38181 JIT ioctl trigger|JIT allocator initialized|trigger completed|PoC status|BUG: KASAN|slab-use-after-free|use-after-free|Oops|panic' \
  "$log" || true
