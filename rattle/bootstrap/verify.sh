#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Compile only the prover CLI and its transitive dependencies with stage 1.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 1 && ( $1 == --plan || $1 == --prepare || $1 =~ ^//[a-zA-Z0-9_./-]+(:[a-zA-Z0-9_.-]+)?$ ) ]] ||
  { echo "Usage: ./rattle-lazy verify --plan|--prepare|//package:target" >&2; exit 2; }
request=$1
source bootstrap/resources.sh
lazy_resources
prepare_source_prover() {
source bootstrap/steps.sh
mkdir -p build
exec 8>build/prover.lock
flock -n 8 || { echo "Another proof bootstrap is active" >&2; exit 1; }
python3 bootstrap/prover-source.py
crates build/prover-cli:rattle >build/prover-plan
if [[ $request == --plan ]]; then
  cat build/prover-plan
  exit 0
fi
stage1=build/stage1/bootstrap
if [[ -L build/lazy-source ]]; then
  stage1=build/lazy-source/stage1/bootstrap
  if [[ ! -x $stage1 ]]; then
    echo "Shared stage 1 is still needed. Saved the prover plan in build/prover-plan." >&2
    exit 3
  fi
  export PATH=$PWD/build/lazy-source/cargo/release:$PATH
elif [[ ! -x $stage1 || -f build/lite.pending ]]; then
  ./bootstrap/stage1.sh --finish
fi
exec 9>build/bootstrap.lock
flock -n 9 || { echo "Local bootstrap busy" >&2; exit 1; }
export ANTT_CACHE_DIR=$PWD/build/prover-antt-cache
generate_sources
dir=build/prover-cache
mkdir -p "$dir"
# A cache entry includes the exact tool and dependency keys. Never mark an
# entry complete until all three outputs have been written successfully.
tool=$(sha256sum "$stage1" bootstrap/{verify,steps}.sh)
key_for() {
  local dep
  echo "$tool"
  find "$(dirname "$(root "$1")")" -type f -name '*.rt' -print0 | sort -z | xargs -0 sha256sum
  for dep in $(dependencies "$1"); do cat "$dir/$(name "$dep").key"; done
}
objects=()
while read -r crate; do
  stem=$dir/$(name "$crate")
  key=$(key_for "$crate" | sha256sum)
  objects+=("$stem.object")
  if [[ -f $stem.key && $(cat "$stem.key") == "$key" && -s $stem.interface && -s $stem.codegen-interface && -s $stem.object ]]; then
    continue
  fi
  echo "Building $crate"
  rm -f "$stem.key" "$dir/linked"
  for kind in interface codegen-interface object; do
    source_step "$stage1" "$dir" "$crate" "$kind"
  done
  echo "$key" > "$stem.key.tmp"
  mv "$stem.key.tmp" "$stem.key"
done <build/prover-plan
image_key=$({ cat "$dir/rattle.key"; git ls-files -z -- bootstrap/image compiler/antt-facade ../antt/crates ../antt/Cargo.* ../antt/rust-toolchain.toml | xargs -0 sha256sum; } | sha256sum)
if [[ ! -x build/lazy-prover || ! -f $dir/linked || $(cat "$dir/linked") != "$image_key" ]]; then
  source_step "$stage1" "$dir" compiler/antt shims
  step "$stage1" "$dir" rattle imports "${objects[@]}"
  workspace=build/cargo/prover-image
  export CARGO_TARGET_DIR=$PWD/build/prover-cargo
  image=$CARGO_TARGET_DIR/$musl/release/image
  build_image "$dir"
  step "$stage1" "$dir" rattle link --unproved --image "$image" "${objects[@]}"
  require_plain_files "$dir/rattle.link"
  install "$dir/rattle.link" build/lazy-prover.tmp
  mv -T build/lazy-prover.tmp build/lazy-prover
  echo "$image_key" > "$dir/linked"
fi
}
label=//:bootstrapped
if [[ ! -x build/rattle || $request == --plan ]]; then
  label=//:lazy-prover
  prepare_source_prover
fi
if [[ $request == --prepare ]]; then exit 0; fi
bazel_bin=bazel
if [[ -x build/tools/bazel ]]; then bazel_bin=$PWD/build/tools/bazel; fi
events=$(mktemp build/proof-events.XXXXXXXX)
trap 'rm -f "$events"' EXIT
"$bazel_bin" build --config=lite --jobs="$JOBS" --local_resources="cpu=$JOBS" --define="rattle_workers=$JOBS" \
  --define=lazy_verify=1 "--//bazel:rattle=$label" --output_groups=lazy_proof \
  --build_event_json_file="$events" "$request"
python3 - "$events" <<'PY'
import json,sys
for line in open(sys.argv[1]):
    event=json.loads(line)
    if any(g["name"]=="lazy_proof" and g.get("fileSets") for g in event.get("completed",{}).get("outputGroup", [])):
        break
else:
    sys.exit("No proof output. Select a proved Rattle library or ordinary binary.")
PY
