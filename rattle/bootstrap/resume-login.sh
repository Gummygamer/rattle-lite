#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f build/lite.pending && ! -e build/lite.deferred && ! -x build/rattle ]] || exit 0
read -r revision boot pid < build/lite.pending
if [[ $boot == "$(cat /proc/sys/kernel/random/boot_id)" && -e /proc/$pid ]]; then exit 0; fi
cg=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup)
log=build/bootstrap.log
echo "Resuming $(date -Is)" >> "$log"
if [[ -s build/lite.target ]]; then
  read -r RATTLE_LITE_TARGET <build/lite.target
  case "$RATTLE_LITE_TARGET" in 1|2|3|5) ;; *) exit 2 ;; esac
  export RATTLE_LAZY=1 RATTLE_LITE_TARGET
fi
if [[ -s build/lite.request ]]; then
  export RATTLE_LAZY=1 RATTLE_LITE_TARGET=1
  export RATTLE_STAGE1_CRATE=$(cat build/lite.request)
fi
/usr/bin/time -v -a -o build/result.txt ./bootstrap-lite.sh >> "$log" 2>&1 &
child=$!
sample() {
  local stage
  stage=$(awk '/^Stage [0-5]$/{s=$2} END{print s+0}' "$log")
  echo "$(date +%s) $stage $(cat "$cg/memory.current") $(awk '$1=="anon"{a=$2} $1=="file"{f=$2} END{print a,f}' "$cg/memory.stat") $(cat "$cg/memory.peak") $(cat "$cg/memory.swap.current")" >> build/memory.tsv
}
while kill -0 "$child" 2>/dev/null; do sample; sleep 5; done
rc=0
wait "$child" || rc=$?
sample
echo "$(date -Is) exit=$rc peak_bytes=$(awk 'NR>1 && $6>p{p=$6} END{print p}' build/memory.tsv)" >> build/result.txt
exit "$rc"
