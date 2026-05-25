#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p build logs

gcc -Wall -Wextra -O0 -g -fsanitize=address -pthread \
  models/mali_uaf_models.c \
  -o build/mali-uaf-models

gcc -Wall -Wextra -O0 -g \
  models/cve_2022_38181_leak_demo.c \
  -o build/cve-2022-38181-controlled-leak-demo

gcc -Wall -Wextra -O0 -g \
  models/lab_only_priv_esc_model.c \
  -o build/lab-only-priv-esc-model

set +e
ASAN_OPTIONS=halt_on_error=0:abort_on_error=0 \
  build/mali-uaf-models cve-2021-28663 \
  > logs/model-cve-2021-28663.log 2>&1
status_2021=$?

ASAN_OPTIONS=halt_on_error=0:abort_on_error=0 \
  build/mali-uaf-models cve-2022-38181 \
  > logs/model-cve-2022-38181.log 2>&1
status_2022=$?

ASAN_OPTIONS=halt_on_error=0:abort_on_error=0 \
  build/mali-uaf-models cve-2023-34970 \
  > logs/model-cve-2023-34970.log 2>&1
status_2023=$?
set +e
ASAN_OPTIONS=halt_on_error=0:abort_on_error=0 \
  build/mali-uaf-models cve-2021-28663-priv-esc \
  > logs/model-cve-2021-28663-priv-esc.log 2>&1
status_2021_pe=$?
set -e

echo "[*] CVE-2021-28663 model exit: $status_2021"
echo "[*] CVE-2022-38181 model exit: $status_2022"
echo "[*] CVE-2023-34970 model exit: $status_2023"
echo "[*] CVE-2021-28663-priv-esc model exit: $status_2021_pe"
echo "[+] logs/model-cve-2021-28663.log"
echo "[+] logs/model-cve-2022-38181.log"
echo "[+] logs/model-cve-2023-34970.log"
echo "[+] logs/model-cve-2021-28663-priv-esc.log"

build/cve-2022-38181-controlled-leak-demo \
  > logs/model-cve-2022-38181-controlled-leak.log 2>&1
echo "[+] logs/model-cve-2022-38181-controlled-leak.log"

build/lab-only-priv-esc-model \
  > logs/model-lab-only-priv-esc.log 2>&1
echo "[+] logs/model-lab-only-priv-esc.log"
