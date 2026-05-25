#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
git_dir="${GIT_LOCAL_DIR:-$repo_root/.gitrepo}"

if [[ ! -d "$git_dir/objects" ]]; then
  cat >&2 <<EOF
Local Git metadata was not found at:
  $git_dir

This workspace can contain a read-only .git mount injected by the runtime.
Restore metadata with:
  cp -a /tmp/maligpu-git "$repo_root/.gitrepo"

Or set GIT_LOCAL_DIR to another git-dir path.
EOF
  exit 1
fi

exec git --git-dir="$git_dir" --work-tree="$repo_root" "$@"
