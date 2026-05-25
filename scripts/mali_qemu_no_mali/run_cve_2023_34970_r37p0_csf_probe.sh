#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

export MALI_FAMILY="${MALI_FAMILY:-valhall}"
export MALI_RELEASE="${MALI_RELEASE:-r37p0}"

exec scripts/mali_qemu_no_mali/run_cve_2023_34970_r44p0_csf_probe.sh "$@"
