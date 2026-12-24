#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Builds the compiler, as build/rattle.
#
#   Stage 0 is antt, which Cargo builds.
#   Stage 1 is a slow compiler with no prover, which antt builds with the reference and a proved backend.
#   Stage 2 is the whole compiler, which stage 1 builds.
#   Stage 3 is a dev build of the same, which stage 2 builds. It is fast enough to run O3.
#   Stage 4 is the same at O3, which stage 3 builds. A checked-in profile guides it; nothing is measured.
#   Stage 5 is that again, which stage 4 builds. The two have to be equal, byte for byte.
#
# Given a compiler, as in `./bootstrap.sh build/rattle`, it has that build stage 1, which is much faster.
# That compiler is then trusted, and no stage has a theorem.

set -euo pipefail

target=${RATTLE_LITE_TARGET:-5}
case "$target" in 1|2|3|5) ;; *) exit 2 ;; esac
given=${1:+$(realpath "$1")}
cd "$(dirname "$0")"
source bootstrap/steps.sh
unset DIRECT_CORE PARSER_SLICE

mkdir -p build
exec 9>build/bootstrap.lock
flock -n 9 || { echo "Bootstrap already running" >&2; exit 1; }
checkpoint=build/lite.pending
resume=false
revision=
if [[ -f $checkpoint ]]; then
  # Old builds started before locking was added. Never adopt one while live.
  read -r saved boot pid < "$checkpoint"
  if [[ $boot == "$(cat /proc/sys/kernel/random/boot_id)" && -e /proc/$pid ]]; then
    echo "Original bootstrap still running" >&2
    exit 1
  fi
fi
if [[ -n ${RATTLE_LITE_JOBS:-} && -z $given ]]; then
  revision=$(git rev-parse HEAD)
  if [[ -f $checkpoint && ${RATTLE_FRESH:-} != 1 ]]; then
    if [[ $saved != "$revision" || -n $(git status --porcelain --untracked-files=normal) ]]; then
      echo "Sources changed. Restore the saved checkout or use ./bootstrap-lite.sh --fresh." >&2
      exit 1
    fi
    resume=true
  fi
fi
if [[ ${RATTLE_LAZY:-} == 1 ]]; then
  if [[ -z $revision || -n $(git status --porcelain) ]]; then
    echo "Lazy bootstrap requires a clean Git checkout." >&2
    exit 1
  fi
  if [[ -x build/rattle && -f build/lite.complete && $(cat build/lite.complete) == "$revision" ]]; then
    exit 0
  fi
  if $resume && [[ -n ${RATTLE_STAGE1_CRATE:-} && -f build/stage1/bootstrap.work/translated.$RATTLE_STAGE1_CRATE ]]; then
    echo "Reusing stage 1 MIR for $RATTLE_STAGE1_CRATE"
    exit 0
  fi
  if $resume && [[ $target == 1 && -x build/stage1/bootstrap ]]; then
    exit 0
  fi
  if $resume && [[ $target != 5 && -x build/stage$target/rattle ]]; then
    exit 0
  fi
fi
if ! $resume; then
  rm -f "$checkpoint" build/lite.complete
  rm -rf build/stage{1..5}
  if [[ -n ${revision:-} && -z $(git status --porcelain --untracked-files=normal) ]]; then
    echo "$revision - -" > "$checkpoint.tmp"
    mv "$checkpoint.tmp" "$checkpoint"
  fi
fi
# A deliberate stage boundary is not an interrupted full build.
if [[ ${RATTLE_LAZY:-} == 1 ]]; then
  echo "$target" > build/lite.target.tmp
  mv build/lite.target.tmp build/lite.target
else
  rm -f build/lite.target
fi
rm -f build/lite.deferred
if [[ -n ${RATTLE_STAGE1_CRATE:-} ]]; then
  echo "$RATTLE_STAGE1_CRATE" >build/lite.request
else
  rm -f build/lite.request
fi
[ "$given" ] || rm -f build/rattle
mkdir -p build/stage{1..5}

# antt trusts its cache, and two builds that share one overwrite each other's modules.
export ANTT_CACHE_DIR=$PWD/build/stage1/antt-cache

echo "Stage 0"
# With a compiler given, antt has little to do, so it isn't worth optimizing fully.
if [[ -n $given || -n ${RATTLE_LITE_JOBS:-} ]]; then
  build_antt --config profile.release.lto=false --config profile.release.codegen-units=16
else
  build_antt
fi
generate_sources
bootstrap/mounts/generate.sh

echo "Stage 1"
if $resume && [[ -x build/stage1/bootstrap ]]; then
  echo "Reusing stage 1"
elif [ "$given" ]; then
  compile "$given" build/stage1 compiler/cli/bootstrap
  link "$given" build/stage1 bootstrap
else
  resume=false
  compile_with_antt build/stage1/bootstrap
fi

# A link publishes its executable by rename only after all prior steps succeed.
# Rebuild the first incomplete stage and all its successors.
for stage in 2 3 4 5; do
  if (( stage > target )); then
    touch build/lite.deferred
    echo "Stage $target ready. Stages $stage through 5 deferred."
    exit 0
  fi
  echo "Stage $stage"
  folder=build/stage$stage
  if $resume && [[ -x $folder/rattle && -f $image ]]; then
    echo "Reusing stage $stage"
    continue
  fi
  resume=false
  rm -rf "$folder"
  mkdir -p "$folder"
  previous=build/stage$((stage - 1))/rattle
  if (( stage == 2 )); then
    previous=build/stage1/bootstrap
    compile_with_prover "$previous" "$folder"
    build_image
  elif (( stage == 3 )); then
    optimize "$previous" "$folder"
  else
    optimize "$previous" "$folder" -O3 --profile compiler/cli/rattle/profile.txt
  fi
  link "$previous" "$folder" rattle --image "$image"
done

diff --recursive --brief build/stage4 build/stage5
install build/stage5/rattle build/rattle.tmp
mv -T build/rattle.tmp build/rattle
if [[ -n $revision && -f $checkpoint ]]; then
  echo "$revision" > build/lite.complete
fi
rm -f "$checkpoint"
echo "Stages 4 and 5 are equal. The compiler is build/rattle, and no theorem covers it."
sha256sum build/rattle
