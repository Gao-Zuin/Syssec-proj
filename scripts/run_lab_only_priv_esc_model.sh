#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p build logs

gcc -Wall -Wextra -O0 -g \
  models/lab_only_priv_esc_model.c \
  -o build/lab-only-priv-esc-model

build/lab-only-priv-esc-model \
  > logs/model-lab-only-priv-esc.log 2>&1

echo "[+] logs/model-lab-only-priv-esc.log"
