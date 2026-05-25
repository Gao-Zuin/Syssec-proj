#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p logs

if [[ ! -x build/cve-2021-28663-poc-aarch64-linux ]]; then
  scripts/build_cve_2021_28663_poc.sh
fi

set +e
qemu-aarch64 build/cve-2021-28663-poc-aarch64-linux \
  2>&1 | tee logs/run-cve-2021-28663-no-device.log
status=${PIPESTATUS[0]}
set -e

echo "[*] qemu exit status: $status"
echo "[*] Without a real Mali device, the expected result is: Open mali0: No such file or directory"
