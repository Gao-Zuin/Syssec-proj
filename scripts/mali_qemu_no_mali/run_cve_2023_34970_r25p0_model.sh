#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

mkdir -p build logs

gcc -Wall -Wextra -O0 -g -fsanitize=address -pthread \
  models/mali_uaf_models.c \
  -o build/mali-uaf-models

set +e
ASAN_OPTIONS=abort_on_error=0:symbolize=1 \
  build/mali-uaf-models cve-2023-34970 \
  > logs/model-cve-2023-34970.log 2>&1
status=$?
set -e

echo "[*] CVE-2023-34970 model exit: $status"
echo "[+] logs/model-cve-2023-34970.log"

ko=${MALI_KO:-sources/nest-mali-driver/bifrost/r25p0/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}
if [[ ! -f "$ko" ]]; then
  KDIR=${KDIR:-build/linux-5.10-kasan} \
    scripts/mali_qemu_no_mali/build_mali_no_mali_module.sh bifrost r25p0
fi

echo "[*] r25p0 module ready for NO_MALI smoke runs: $ko"
echo "[!] Note: public NVD enrichment lists CVE-2023-34970 CPEs as r44p0; this script keeps the project on r25p0 but reproduces 34970 as the existing local race model."
