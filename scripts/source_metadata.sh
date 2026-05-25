#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

show_repo() {
  local name=$1
  local dir=$2

  echo "[*] $name"
  if [[ ! -d "$dir/.git" ]]; then
    echo "  MISSING: $dir"
    return 1
  fi

  printf "  path:   %s\n" "$dir"
  printf "  remote: %s\n" "$(git -C "$dir" remote get-url origin)"
  printf "  branch: %s\n" "$(git -C "$dir" branch --show-current)"
  printf "  head:   %s\n" "$(git -C "$dir" rev-parse HEAD)"
  echo
}

show_repo "Bootlin GitHub Mali r8p0 driver" sources/bootlin-mali-driver
show_repo "Nest Mali driver mirror" sources/nest-mali-driver
show_repo "Google Pixel raviole GPU module" sources/google-modules-gpu-raviole-5.10-android12-qpr3

echo "[*] Vulnerable release markers"
rg -n "MALI_RELEASE_NAME" \
  sources/nest-mali-driver/bifrost/r37p0/kernel/drivers/gpu/arm/midgard/Kbuild \
  sources/nest-mali-driver/bifrost/r44p0/kernel/drivers/gpu/arm/midgard/Kbuild \
  sources/nest-mali-driver/bifrost/r44p1/kernel/drivers/gpu/arm/midgard/Kbuild \
  sources/nest-mali-driver/valhall/r44p0/kernel/drivers/gpu/arm/midgard/Kbuild

echo
echo "[*] Selected lab targets"
echo "  CVE-2022-38181: Pixel 6 raviole driver source, JIT/evictable memory UAF model."
echo "  CVE-2023-34970: r44p0 driver source, public-advisory memory/race surface."
echo "  GitHub mirror: bootlin/mali-driver r8p0, based on Arm official r8p0-01rel0."
echo "  r37p0/r44p0 NO_MALI module builds are scripted in scripts/build_mali_no_mali_module.sh."
