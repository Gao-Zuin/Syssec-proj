#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

tools=(
  git gcc clang make
  aarch64-linux-gnu-gcc
  qemu-aarch64 qemu-system-aarch64
  gdb-multiarch
  pahole jq
)

echo "[*] Host"
uname -a
echo

echo "[*] Toolchain"
for tool in "${tools[@]}"; do
  if command -v "$tool" >/dev/null 2>&1; then
    printf "  %-24s %s\n" "$tool" "$(command -v "$tool")"
  else
    printf "  %-24s MISSING\n" "$tool"
  fi
done
echo

echo "[*] Workspace"
du -sh . sources pocs build logs 2>/dev/null || true
echo

echo "[*] Key files"
test -f sources/google-modules-gpu-raviole-5.10-android12-qpr3/mali_kbase/mali_kbase_mem_linux.c
test -f sources/google-modules-gpu-raviole-5.10-android12-qpr3/mali_kbase/mali_kbase_mem.c
test -f sources/nest-mali-driver/bifrost/r44p0/kernel/drivers/gpu/arm/midgard/Kbuild
test -f sources/nest-mali-driver/bifrost/r44p1/kernel/drivers/gpu/arm/midgard/Kbuild
test -f sources/nest-mali-driver/valhall/r44p0/kernel/drivers/gpu/arm/midgard/Kbuild
echo "  OK"
