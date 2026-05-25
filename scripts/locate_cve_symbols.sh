#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

gpu_src=sources/google-modules-gpu-raviole-5.10-android12-qpr3/mali_kbase

echo "[*] CVE-2022-38181 relevant symbols"
rg -n \
  "kbase_mem_evictable_reclaim_scan_objects|kbase_jit_backing_lost|kbase_jit_allocate_process|kbase_jit_free_process|kbase_jit_free\\(|jit_alloc\\[|KBASE_REG_DONT_NEED" \
  "$gpu_src"
