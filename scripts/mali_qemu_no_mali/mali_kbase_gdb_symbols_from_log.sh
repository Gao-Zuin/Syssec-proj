#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "usage: $0 <qemu-log> [mali_kbase.ko]" >&2
  exit 2
fi

log=$1
ko=${2:-sources/nest-mali-driver/valhall/r44p0/kernel/drivers/gpu/arm/midgard/mali_kbase.ko}

if [[ ! -f "$log" ]]; then
  echo "missing log: $log" >&2
  exit 2
fi

if [[ ! -f "$ko" ]]; then
  echo "missing module: $ko" >&2
  exit 2
fi

section_addr() {
  local section=$1
  awk -v section="$section" '
    $0 ~ "\\[init\\] section " section "=" {
      sub(/^.*=/, "", $0);
      gsub(/\r/, "", $0);
      addr = $0;
    }
    END {
      if (addr != "")
        print addr;
    }
  ' "$log"
}

text=$(section_addr ".text")
if [[ -z "$text" ]]; then
  echo "could not find .text address in log: $log" >&2
  echo "run the CSF runner after this patch so it prints /sys/module/mali_kbase/sections" >&2
  exit 1
fi

printf "add-symbol-file %q %s" "$ko" "$text"
for sec in .text.unlikely .text.exit .text.startup .init.text .rodata .rodata.str1.1 .rodata.str1.8 .data .bss; do
  addr=$(section_addr "$sec")
  if [[ -n "$addr" ]]; then
    printf " -s %s %s" "$sec" "$addr"
  fi
done
printf "\n"
