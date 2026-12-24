#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp bootstrap{,-lite}.sh "$tmp/"
cd "$tmp"
git init -q
mkdir -p bootstrap/mounts
ln -s /bin/true bootstrap/mounts/generate.sh
echo /build/ > .gitignore
cat > bootstrap/steps.sh <<'STEPS'
image=build/image
build_antt() { :; }
generate_sources() { :; }
compile_with_antt() {
  if [[ ! -f $1.batch ]]; then touch "$1.batch"; exit 21; fi
  touch "$1"; chmod +x "$1"
}
compile_with_prover() { echo stage2 >>build/trace; }
build_image() { touch "$image"; }
optimize() {
  if [[ $2 == build/stage4 && ! -e build/interrupted ]]; then
    touch build/interrupted "$2/partial"
    exit 22
  fi
}
link() { echo binary > "$2/$3"; chmod +x "$2/$3"; }
STEPS
git add .
git -c user.name=test -c user.email=test@example.invalid commit -qm test
expect() {
  local rc=0
  ./bootstrap-lite.sh || rc=$?
  test "$rc" = "$1"
}
expect 21
touch changed
expect 1
rm changed
expect 22
expect 0
test "$(wc -l < build/trace)" = 1
test -x build/rattle
test ! -e build/lite.pending
