#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Assemble just the stage 1 parser, optionally reusing the shared translations.
set -euo pipefail
[[ $# == 1 ]] || { echo "Expected FILE, --plan or --prepare" >&2; exit 2; }
case "$1" in --plan|--prepare) ;; *) input=$(realpath -e "$1");; esac
cd "$(dirname "$0")/.."
source bootstrap/steps.sh
unset DIRECT_CORE RATTLE_STAGE1_CRATE PARSER_SLICE
plan=$(crates compiler/syntax)
if [[ $1 == --plan ]]; then echo "$plan"; exit 0; fi
mkdir -p build/parser
shared=
if [[ -L build/lazy-source ]]; then
  shared=$(realpath -e build/lazy-source)
  work=$shared/stage1/bootstrap.work
fi
fingerprint() {
  sha256sum bootstrap/parser/slice.py bootstrap/parser/src/main.rt bootstrap/parser.sh reference/stage0/stage0.sh bootstrap/{steps,modules,assemble}.sh bootstrap/{skipped,uncompiled}
  for crate in $plan; do
    sha256sum "${crate%:*}/BUILD.bazel"
    find "${crate%:*}/src" -name '*.rt' -type f -print0 | sort -z | xargs -0 sha256sum
  done
  git rev-parse HEAD:rattle/reference/src HEAD:rattle/bootstrap/backend HEAD:rattle/bootstrap/proof HEAD:antt
  if [[ -n $shared ]]; then sha256sum "$shared/cargo/release/antt"; fi
}
key=$(fingerprint | sha256sum | cut -d' ' -f1)
out=$PWD/build/parser/$key
run_parser() {
  if [[ $1 == --prepare ]]; then echo "$out/parser"; exit 0; fi
  local rc=0
  "$out/parser" <"$input" || rc=$?
  case $rc in
    0) echo "Syntax accepted: $input" ;;
    1) echo "Syntax rejected: $input" >&2 ;;
    2) echo "Could not read UTF-8 source: $input" >&2 ;;
    *) echo "Parser failed (status $rc)" >&2 ;;
  esac
  exit "$rc"
}
if [[ -x $out/parser ]]; then run_parser "$1"; fi
exec 9>build/bootstrap.lock
flock -n 9 || { echo "Local bootstrap busy" >&2; exit 1; }
source bootstrap/resources.sh
lazy_resources
export ANTT_CACHE_DIR=$PWD/build/direct-cache
mkdir -p "$out/work/src"
if [[ -z $shared ]]; then
  build_antt --config profile.release.lto=false --config profile.release.codegen-units=16
  export ANTT=$PWD/build/cargo/release/antt
  for crate in $plan; do
    echo "$(name "$crate") $PWD/$(root "$crate")" $(for dep in $(dependencies "$crate"); do name "$dep"; done)
  done >"$out/crates"
else
  export ANTT=$shared/cargo/release/antt
  [[ -s $work/src/Seen_syntax.antt ]] || { echo "Stage 1 syntax declarations are needed" >&2; exit 3; }
  sed -n 's/^from Build\.Crate_\([a-z0-9_]*\) use .*/\1/p' "$work/src/Seen_syntax.antt" >"$out/names"
  diff -u <(for crate in $plan; do name "$crate"; done) "$out/names"
  awk 'NR==FNR{take[$1]=1; next} $1 in take' "$out/names" "$shared/stage1/bootstrap.crates" >"$out/crates"
  # The shared calls file changes during assembly. Recover intervals from
  # the persistent end table and named crate boundaries instead.
  python3 bootstrap/parser/slice.py "$work" "$out" >"$out/work/slice"
  (
    cd "$out/work"
    seed() {
      [[ -s $work/$1 && -s $work/src/$1.antt ]] || { echo "Awaiting stage 1 batch $1" >&2; exit 3; }
      cp "$work/$1" .
      cp "$work/src/$1.antt" src/
      echo "pub mod $1"
    }
    while read -r name; do seed "Crate_$name"; done <../names
    while read -r start end name; do seed "Mir$start"; done <slice
  ) >"$out/seed"
  touch "$out/work/src/Lib.antt"
  sort -u "$out/seed" "$out/work/src/Lib.antt" >"$out/modules"
  mv "$out/modules" "$out/work/src/Lib.antt"
  echo "Using $(wc -l < "$out/names") stage 1 crates and $(wc -l < "$out/work/slice") MIR batches" >&2
  export PARSER_SLICE=1
fi
echo "app $PWD/bootstrap/parser/src/main.rt core syntax std" >>"$out/crates"
WORK=$out/work SKIPPED=$PWD/bootstrap/skipped UNCOMPILED=$PWD/bootstrap/uncompiled \
  reference/stage0/stage0.sh --unproved "$out/crates" "$out/parser"
flock -u 9
run_parser "$1"
