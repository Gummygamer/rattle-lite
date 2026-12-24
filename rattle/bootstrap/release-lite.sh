#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Keep the seed and working compiler untouched during source reproduction.
set -euo pipefail
cd "$(dirname "$0")/../.."
rev=$(git rev-parse HEAD)
[[ -z $(git status --porcelain) ]] || { echo 'Commit changes before reproducing a release.' >&2; exit 1; }
dest=$PWD/rattle/build/releases/$rev
mkdir -p "$dest"
exec 8>"$dest/release.lock"
flock -n 8 || { echo 'Release already running' >&2; exit 1; }
if [[ ! -d $dest/source ]]; then
  work=$(mktemp -d "$dest/checkout.XXXXXXXX")
  trap 'rm -rf "$work"' EXIT
  git clone --quiet --local --no-checkout . "$work"
  git -C "$work" checkout --quiet --detach "$rev"
  mv -T "$work" "$dest/source"
fi
cd "$dest/source/rattle"
[[ $(git rev-parse HEAD) == "$rev" && -z $(git status --porcelain) ]] || exit 1
unset RATTLE_STAGE1_CRATE RATTLE_FRESH RATTLE_LAZY RATTLE_LITE_TARGET
if [[ ! -x build/rattle || ! -f build/lite.complete || $(cat build/lite.complete) != "$rev" ]]; then
  ./bootstrap-lite.sh
fi
if [[ -x $dest/../../tools/bazel ]]; then export PATH="$dest/../../tools:$PATH"; fi
./rattle-lite developer check
echo "Release compiler: $PWD/build/rattle"
