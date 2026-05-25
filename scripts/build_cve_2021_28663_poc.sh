#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p build logs

aarch64-linux-gnu-gcc \
  -Wall -Wextra -O0 -g -static -fno-pie -no-pie \
  pocs/CVE-2021-28663/mali_poc.c \
  -o build/cve-2021-28663-poc-aarch64-linux \
  2>&1 | tee logs/build-cve-2021-28663-linux-aarch64.log

echo "[+] build/cve-2021-28663-poc-aarch64-linux"
