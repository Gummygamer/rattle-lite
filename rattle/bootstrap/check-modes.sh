#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/rattle"/{bootstrap,build/tools}
cp rattle-lite rattle-lazy "$tmp/rattle/"
cp bootstrap/{verify,resources,release-lite}.sh "$tmp/rattle/bootstrap/"
cd "$tmp/rattle"
export RATTLE_MAX_JOBS=1
if ./rattle-lite developer build; then exit 1; fi
ln -s /bin/true build/rattle
cat >build/tools/bazel <<'MOCK'
#!/bin/bash
set -eu
echo "$@" >build/args
for arg; do
  if [[ $arg == --build_event_json_file=* ]]; then
    echo '{"completed":{"outputGroup":[{"name":"lazy_proof","fileSets":[{}]}]}}' >"${arg#*=}"
  fi
done
MOCK
chmod +x build/tools/bazel
test "$(./rattle-lite runtime prepare)" = "$PWD/build/rattle"
./rattle-lite runtime bazel build //example
grep -q -- '--config=lite .*--jobs=1 .*--define=rattle_workers=1 .*//:bootstrapped //example' build/args
./rattle-lite developer build
grep -q 'build .*//compiler/cli/rattle:rattle.lite$' build/args
./rattle-lite developer run --help
grep -q 'run .*rattle.lite -- --help$' build/args
./rattle-lite developer code //compiler/syntax
grep -q -- '--output_groups=code //compiler/syntax' build/args
./rattle-lite developer trial //compiler/syntax:syntax --only foo
grep -q 'syntax.dev -- --only foo' build/args
./rattle-lite developer verify //compiler/syntax
grep -q -- '--output_groups=lazy_proof' build/args
./rattle-lite developer check
grep -q 'test .*//compiler:proved //compiler:verdicts' build/args
echo /build/ >.gitignore
cat >bootstrap-lite.sh <<'MOCK'
#!/bin/bash
set -eu
mkdir -p build/tools
ln -s /bin/true build/rattle
ln -s /bin/true build/tools/bazel
git rev-parse HEAD >build/lite.complete
MOCK
chmod +x bootstrap-lite.sh
git -C .. init -q
git -C .. add .
git -C .. -c user.name=Test -c user.email=test@example.org commit -qm fixture
./rattle-lite developer release
./rattle-lite developer release
test -L build/releases/"$(git rev-parse HEAD)"/source/rattle/build/rattle
test "$(readlink build/rattle)" = /bin/true
