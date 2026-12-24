#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
[[ $# == 2 ]] || { echo "Expected INPUT.rt OUTPUT" >&2; exit 2; }
input=$(realpath -e "$1")
output=$(realpath -m "$2")
[[ $input == *.rt && $input != *[[:space:]]* && ! -e $output && ! -L $2 ]] ||
  { echo "Expected a .rt path without whitespace and a new output path" >&2; exit 2; }
cd "$(dirname "$0")/.."
echo "Unproved reference compilation. No contract, borrow or memory safety guarantees." >&2
mkdir -p build
exec 9>build/bootstrap.lock
flock -n 9 || { echo "Local bootstrap busy" >&2; exit 1; }
source bootstrap/steps.sh
source bootstrap/resources.sh
lazy_resources
if [[ -x build/lazy-source/cargo/release/antt ]]; then
  ANTT=$(realpath build/lazy-source/cargo/release/antt)
else
  build_antt --config profile.release.lto=false --config profile.release.codegen-units=16
  ANTT=$PWD/build/cargo/release/antt
fi
unset DIRECT_CORE RATTLE_STAGE1_CRATE PARSER_SLICE
shared=$PWD/build/lazy-source
if [[ -s $shared/stage1/bootstrap.work/src/Crate_core.antt && -f $shared/lite.pending ]]; then
  read -r revision _ < "$shared/lite.pending"
  if git diff --quiet "$revision" -- library/core compiler reference/src reference/stage0/src ../antt &&
     [[ -z $(git ls-files --others --exclude-standard -- library/core compiler reference/src reference/stage0/src ../antt) ]]; then
    export DIRECT_CORE=$shared/stage1/bootstrap.work
    echo "Reusing trusted core from the shared bootstrap" >&2
  fi
fi
export ANTT ANTT_CACHE_DIR=$PWD/build/direct-cache
work=$(mktemp -d "$PWD/build/direct.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
printf 'core %s\napp %s\n' "$PWD/library/core/src/lib.rt" "$input" > "$work/crates"
WORK=$work/work reference/stage0/stage0.sh --unproved "$work/crates" "$work/app"
publish=$(mktemp -- "${output}.XXXXXXXX")
trap 'rm -f -- "$publish"; rm -rf "$work"' EXIT
install -m 755 "$work/app" "$publish"
ln -T -- "$publish" "$output"
