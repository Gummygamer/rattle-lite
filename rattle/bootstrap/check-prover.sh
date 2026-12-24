#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Simulate the expensive compiler processes, exercising the actual cache logic.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/rattle/bootstrap"
cp bootstrap/{verify,resources,steps}.sh "$tmp/rattle/bootstrap/"
cd "$tmp/rattle"
git -C .. init -q
mkdir bazel
echo '"-Ctest"' >bazel/rust.bzl
mkdir -p build/stage1 library/core/src compiler/antt/src build/prover-cli/src
touch bootstrap/prover-source.py
echo core > library/core/src/lib.rt
echo antt > compiler/antt/src/lib.rt
echo cli > build/prover-cli/src/main.rt
touch library/core/BUILD.bazel compiler/antt/BUILD.bazel
echo '    "//compiler/antt",' >build/prover-cli/BUILD.bazel
cat >>bootstrap/steps.sh <<'STEPS'
generate_sources() { :; }
build_image() { :; }
STEPS
cat >build/stage1/bootstrap <<'STAGE'
#!/bin/bash
set -eu
echo "$1 $5" >>build/trace
if [[ $1 == object && $5 == antt && ! -f build/retry ]]; then exit 42; fi
echo "$1" > "$7"
STAGE
chmod +x build/stage1/bootstrap
rc=0
bootstrap/verify.sh --prepare || rc=$?
test "$rc" = 42
touch build/retry
bootstrap/verify.sh --prepare
test -x build/lazy-prover
test "$(grep -c '^object core$' build/trace)" = 1
cp build/trace build/first
bootstrap/verify.sh --prepare
cmp build/trace build/first
echo changed >>compiler/antt/src/lib.rt
bootstrap/verify.sh --prepare
test "$(grep -c '^object core$' build/trace)" = 1
test "$(grep -c '^object rattle$' build/trace)" = 2
