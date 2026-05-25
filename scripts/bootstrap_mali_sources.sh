#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p sources

clone_if_missing() {
  local dir=$1
  local url=$2
  shift 2

  if [[ -d "$dir/.git" ]]; then
    echo "[=] $dir already exists"
    git -C "$dir" remote -v | sed 's/^/    /'
    git -C "$dir" rev-parse --short HEAD | sed 's/^/    HEAD /'
    return 0
  fi

  echo "[+] cloning $url -> $dir"
  git clone "$@" "$url" "$dir"
}

clone_if_missing \
  sources/bootlin-mali-driver \
  https://github.com/bootlin/mali-driver.git \
  --depth 1

clone_if_missing \
  sources/nest-mali-driver \
  https://nest-open-source.googlesource.com/manifest_repos/mali-driver

clone_if_missing \
  sources/google-modules-gpu-raviole-5.10-android12-qpr3 \
  https://android.googlesource.com/kernel/google-modules/gpu \
  --branch android-gs-raviole-5.10-android12-qpr3 --depth 1

echo
echo "[+] vulnerable source trees ready under sources/"
