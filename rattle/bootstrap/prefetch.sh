#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Compute a requested stage-1 crate ahead of a single-worker bootstrap.
# The main process alone maintains Lib.antt and assembles the result.
set -euo pipefail
cd "$(dirname "$0")/.."
source bootstrap/resources.sh
lazy_resources
shared=$(realpath build/lazy-source)
live=$shared/stage1/bootstrap.work
exec 7>build/prefetch.lock
flock -n 7 || exit 1
[[ -s $live/src/Seen_$1.antt && -s $shared/lite.pending ]]
read -r revision _ < "$shared/lite.pending"
owner=$(dirname "$shared")
[[ $(git -C "$owner" rev-parse HEAD) == "$revision" && -z $(git -C "$owner" status --porcelain) ]]
# The active build created this immutable batch list during the serial pass.
# Snapshot it before reading any work. A different phase uses a different format.
dest=$PWD/build/prefetch/$revision
mkdir -p "$dest"
scratch=$(mktemp -d "$dest/incoming.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/src"
cp "$live/calls" "$scratch/schedule"
awk -v c="$1" 'NF!=3 || $1!~/^[0-9]+$/ || $2!~/^[0-9]+$/ || $1!=end+0 {exit 1}
  {end=$2} $3==c {print; n++} END {if(!n) exit 1}' "$scratch/schedule" > "$scratch/request"
export ANTT=$shared/cargo/release/antt ANTT_CACHE_DIR=$dest/cache
export imports=$owner/reference/stage0/imports
source "$owner/bootstrap/modules.sh"
cd "$scratch"
cp "$live/antt-project.json" .
cp "$live/src/Seen_$1.antt" src/
echo "pub mod Seen_$1" >src/Lib.antt
while read -r module; do
  cp "$live/src/$module.antt" src/
  echo "pub mod $module" >>src/Lib.antt
done < <(sed -n 's/^from Build\.\(Crate_[a-z0-9_]*\) use .*/\1/p' "src/Seen_$1.antt")
# Cache keys cover all named input modules, batch intervals and checker.
key=$( { sha256sum request "$ANTT" "$imports" "src/Seen_$1.antt"; sed -n 's/^pub mod \(Crate_.*\)$/src\/\1.antt/p' src/Lib.antt | xargs sha256sum; } | sha256sum | cut -d' ' -f1)
export live
translate_requested() {
  if [[ -s $live/Mir$1 ]]; then return; fi
  echo "translate_batch Seen_$3 $1 $2" | evaluate "Mir$1" Translated "Seen_$3"
}
export -f translate_requested
# Only completed translations persist. Large input modules are temporary.
mkdir -p "$dest/$key"
while read -r start end crate; do
  if [[ -s $dest/$key/Mir$start ]]; then cp "$dest/$key/Mir$start" .; fi
done <request
each translate_requested <request
cmp schedule "$live/calls"
[[ $(git -C "$owner" rev-parse HEAD) == "$revision" && -z $(git -C "$owner" status --porcelain) ]]
while read -r start end crate; do
  [[ ! -s $live/Mir$start ]] || continue
  # Atomic no-replace publication. Never modify an existing result or a .out file.
  cp "Mir$start" "$dest/$key/Mir$start.tmp"
  mv -T "$dest/$key/Mir$start.tmp" "$dest/$key/Mir$start"
  temp=$(mktemp "$live/.lazy.XXXXXXXX")
  cp "Mir$start" "$temp"
  ln "$temp" "$live/Mir$start" || test -s "$live/Mir$start"
  rm -f "$temp"
done < request
echo "Saved stage 1 MIR for $1"
