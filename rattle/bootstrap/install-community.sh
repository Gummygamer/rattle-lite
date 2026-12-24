#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
work=$(mktemp -d build/install.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
base=rattle-3237c14-x86_64-linux-unofficial
archive=b0a3ca8cc02c5050f6f4cde44fdf06839f2ff4f4ab9d946fd779bab5e988b8cc
binary=f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0
if [[ -n ${1:-} ]]; then
  cp "$1" "$work/archive"
else
  curl -fLsS --proto '=https' --proto-redir '=https' "https://github.com/Kulikov2001/rattle/releases/download/unofficial-build-3237c14/$base.tar.xz" -o "$work/archive"
fi
echo "$archive  $work/archive" | sha256sum -c -
tar -xJOf "$work/archive" "$base/rattle" >"$work/rattle"
echo "$binary  $work/rattle" | sha256sum -c -
chmod 755 "$work/rattle"
"$work/rattle" --help >"$work/help"
grep -q 'usage: rattle STEP' "$work/help"
mv -T "$work/archive" build/community.tar.xz
mv -T "$work/rattle" build/community-rattle
if [[ ! -e build/rattle && ! -L build/rattle ]]; then
  ln -s community-rattle build/rattle
elif [[ ! build/rattle -ef build/community-rattle ]]; then
  echo 'Existing build/rattle preserved. Move it aside and rerun to activate the community compiler.' >&2
  exit 1
fi
