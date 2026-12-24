#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
owner=$tmp/shared
work=$owner/build/stage1/bootstrap.work
mkdir -p "$work/src" "$owner"/{bootstrap,reference/stage0,build/cargo/release}
cp bootstrap/modules.sh "$owner/bootstrap"
touch "$owner/reference/stage0/imports" "$work/antt-project.json"
echo 'from Build.Crate_test use value as Crate_test' > "$work/src/Seen_test.antt"
echo module > "$work/src/Crate_test.antt"
printf '0 1 test\n1 2 test\n2 3 later\n' > "$work/calls"
echo original > "$work/Mir0"
cat > "$owner/build/cargo/release/antt" <<'CHECKER'
#!/bin/bash
echo synthetic
CHECKER
chmod +x "$owner/build/cargo/release/antt"
echo /build/ > "$owner/.gitignore"
git -C "$owner" init -q
git -C "$owner" add .
git -C "$owner" -c user.name=test -c user.email=test@example.invalid commit -qm test
echo "$(git -C "$owner" rev-parse HEAD) - -" > "$owner/build/lite.pending"
mkdir -p "$tmp/local"/{bootstrap,build}
cp bootstrap/{prefetch,resources}.sh "$tmp/local/bootstrap/"
ln -s "$owner/build" "$tmp/local/build/lazy-source"
RATTLE_MAX_JOBS=1 "$tmp/local/bootstrap/prefetch.sh" test
test "$(cat "$work/Mir0")" = original
test "$(cat "$work/Mir1")" = synthetic
test ! -e "$work/Mir2"
