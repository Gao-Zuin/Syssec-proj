#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

scripts/bootstrap_mali_sources.sh
echo
scripts/check_env.sh
echo
scripts/source_metadata.sh
echo
scripts/locate_cve_symbols.sh
echo
scripts/locate_cve_2023_34970_symbols.sh
echo
scripts/build_cve_2021_28663_poc.sh
scripts/run_no_device_smoke_test.sh
echo
scripts/build_and_run_models.sh

echo
echo "[+] Lab verification complete"
echo "    Logs: logs/"
