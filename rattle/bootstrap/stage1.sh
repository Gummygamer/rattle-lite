#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 ]] || { echo "Expected --plan, a stage 1 crate name or --finish" >&2; exit 2; }
source bootstrap/steps.sh
mapfile -t labels < <(crates compiler/cli/bootstrap)
names=()
for label in "${labels[@]}"; do names+=("$(name "$label")"); done
case $1 in
  --plan) printf '%s\n' "${names[@]}"; exit 0 ;;
  --finish) unset RATTLE_STAGE1_CRATE ;;
  *)
    [[ $1 =~ ^[a-zA-Z0-9_]+$ && " ${names[*]} " == *" $1 "* ]] ||
      { echo "Unknown stage 1 crate $1" >&2; exit 2; }
    export RATTLE_STAGE1_CRATE=$1 ;;
esac
if [[ -L build/lazy-source ]]; then
  # Only the original process may update the module list or link the compiler.
  work=build/lazy-source/stage1/bootstrap.work
  if [[ -x build/lazy-source/stage1/bootstrap ]]; then echo "Shared stage 1 ready"; exit 0; fi
  if [[ $1 != --finish && -s $work/calls ]]; then
    read -r done_count total < <(awk -v c="$1" -v dir="$work" '$3==c && NF==3 && $1~/^[0-9]+$/ {
      n++; f=dir "/Mir" $1; if ((getline line < f)>0) k++; close(f)
    } END{print k+0,n+0}' "$work/calls")
    echo "Shared stage 1: $done_count/$total saved MIR batches for $1"
    if (( total > 0 && done_count == total )); then exit 0; fi
    if (( total > 0 )); then exec bootstrap/prefetch.sh "$1"; fi
  fi
  echo "Shared bootstrap in progress. No concurrent writer started." >&2
  exit 3
fi
export RATTLE_LAZY=1 RATTLE_LITE_TARGET=1
exec ./bootstrap-lite.sh
