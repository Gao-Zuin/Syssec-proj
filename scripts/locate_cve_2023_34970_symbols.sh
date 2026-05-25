#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

bifrost_r44p0=sources/nest-mali-driver/bifrost/r44p0/kernel/drivers/gpu/arm/midgard
bifrost_r44p1=sources/nest-mali-driver/bifrost/r44p1/kernel/drivers/gpu/arm/midgard
valhall_r44p0=sources/nest-mali-driver/valhall/r44p0/kernel/drivers/gpu/arm/midgard

echo "[*] Release markers"
rg -n "MALI_RELEASE_NAME" \
  "$bifrost_r44p0/Kbuild" \
  "$bifrost_r44p1/Kbuild" \
  "$valhall_r44p0/Kbuild"

echo
echo "[*] Public advisory surface: r44p0 memory processing / CSF / MMU paths"
rg -n \
  "BASE_MEM|MEM_.*COMMIT|KBASE_IOCTL|kbase_mem|kbase_mmu|kbase_csf|queue|group|tiler|trace_buffer|sync|gpu_alloc|cpu_alloc|nents|nr_pages" \
  "$valhall_r44p0/mali_kbase_mem.c" \
  "$valhall_r44p0/mali_kbase_mem_linux.c" \
  "$valhall_r44p0/mmu/mali_kbase_mmu.c" \
  "$valhall_r44p0/csf/mali_kbase_csf.c" \
  "$valhall_r44p0/csf/mali_kbase_csf_kcpu.c" \
  "$valhall_r44p0/csf/mali_kbase_csf_tiler_heap.c" \
  "$valhall_r44p0/csf/mali_kbase_csf_trace_buffer.c" \
  | sed -n '1,220p'

echo
echo "[*] r44p0 -> r44p1 diff created at build/bifrost-r44p0-to-r44p1.diff"
diff -ru --exclude=.git "$bifrost_r44p0" "$bifrost_r44p1" \
  > build/bifrost-r44p0-to-r44p1.diff || true
wc -l build/bifrost-r44p0-to-r44p1.diff
