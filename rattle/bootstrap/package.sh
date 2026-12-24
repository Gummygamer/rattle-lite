#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Run from the checkout. The service passes the pinned source and compiler commits.
set -euo pipefail
cd "$(dirname "$0")/../.."
community=false
if [[ ${1:-} == --community ]]; then
  community=true
  source_rev=$(git rev-parse HEAD)
  name=rattle-lite-linux-x86_64-community-${source_rev:0:9}
  compiler_rev=3237c1496bb7566637d2bacf51c67d8c984d4e56
else
name=rattle-lite-linux-x86_64-stage2
source_rev=$(git rev-parse "${1:-HEAD}^{commit}")
compiler_rev=${2:-$(git -C "$(realpath live-bootstrap)/.." rev-parse HEAD)}
fi
destination=$HOME/Downloads
mkdir -p "$destination"
work=$(mktemp -d "$destination/.rattle-package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
if $community; then
  compiler=rattle/build/community-rattle
  echo "f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0  $compiler" | sha256sum -c -
  echo "b0a3ca8cc02c5050f6f4cde44fdf06839f2ff4f4ab9d946fd779bab5e988b8cc  rattle/build/community.tar.xz" | sha256sum -c -
elif [[ ${3:-} == --test ]]; then
  destination=$work
  compiler=$work/test-driver
  printf '#!/bin/sh\necho "usage: rattle STEP test fixture"\n' >"$compiler"
  chmod +x "$compiler"
else
  compiler=live-bootstrap/stage2/rattle
  [[ -x $compiler && $(git -C "$(realpath live-bootstrap)/.." rev-parse HEAD) == "$compiler_rev" ]]
  grep -q ' exit=0 peak_bytes=' live-bootstrap/result.txt
fi
# Only the new manual development target may differ in the compiler tree.
paths=(antt x86-model rattle/{compiler,library,logic})
if $community; then
  cli=rattle/compiler/cli/rattle/BUILD.bazel
  # Pin the reviewed BUILD file, including the existing verdict target.
  [[ $(git rev-parse "$source_rev:$cli") == 05b3edb7f8659a192944c46417dcf86052804f75 ]]
  paths+=(":(exclude)$cli")
fi
git diff --quiet "$compiler_rev" "$source_rev" -- "${paths[@]}"
test -s rattle/build/notices/README.md
root=$work/$name
mkdir -p "$root/bin"
git archive "$source_rev" | tar -x -C "$root"
install -D "$compiler" "$root/rattle/build/rattle"
ln -s ../rattle/build/rattle "$root/bin/rattle"
install live-bootstrap/cargo/release/antt "$root/bin/antt"
install rattle/build/tools/bazel "$root/bin/bazel"
cp -a rattle/build/notices "$root/notices"
"$root/bin/bazel" --batch --output_user_root="$work/bazel-cache" license >"$root/notices/Bazel.txt"
test -s "$root/notices/Bazel.txt"
cat > "$root/bin/rattle-bazel" <<'RUN'
#!/bin/bash
set -eu
cd "$(dirname "$0")/../rattle"
command=${1:?Expected a Bazel command}
shift
exec ../bin/bazel "$command" --config=lite "$@"
RUN
chmod +x "$root/bin/rattle-bazel"
cat >"$root/START-HERE.md" <<'DOC'
# Rattle Lite for Linux x86-64 with AVX2

Extract the whole directory to a writable path without spaces. From that directory run

```sh
sha256sum -c SHA256SUMS
./bin/rattle --help
echo hello | ./bin/rattle-bazel run //tests/programs/cat
```

The compiler and prover are already built. The example uses the bundled Bazel
and Lite settings. Initial builds need network access, GCC, and disk space for
dependencies and caches. Keep the source, libraries and notices together.
Use the bin commands above. The source checkout's bootstrap and lazy build
scripts are for development and may require Git history or additional tools.

This is a research preview for trusted programs. Stage 2 includes the prover.
It has not undergone the stage 4/5 reproducibility comparison. The bootstrap
compiler itself has no correctness theorem. See rattle/docs/THREAT_MODEL.md.
DOC
printf 'Rattle Lite source %s\nCompiler checkout %s\nStage 2\n' "$source_rev" "$compiler_rev" >"$root/VERSION"
if $community; then
  ln -s ../rattle/rattle-lite "$root/bin/rattle-lite"
  mkdir -p "$root/rattle/build/tools" "$root/notices/community"
  ln -s ../../../bin/bazel "$root/rattle/build/tools/bazel"
  install "$(rattle/rattle-lazy parse --prepare)" "$root/bin/rattle-parse"
  tar -xJf rattle/build/community.tar.xz --strip-components=1 --exclude='*/rattle' -C "$root/notices/community"
  sed -i '/^command=/,$d' "$root/bin/rattle-bazel"
  echo 'exec ./rattle-lazy bazel "$@"' >>"$root/bin/rattle-bazel"
  sed -i '/^This is a research preview/,$d' "$root/START-HERE.md"
  cat >>"$root/START-HERE.md" <<'END'
Use ./bin/rattle-lite runtime prepare to locate the seed compiler.
Use ./bin/rattle-lite developer build to build the editable compiler.
See rattle/README.md for incremental checks. Release reproduction requires a Git checkout.
Run ./bin/rattle-parse < file.rt for standalone syntax checking (exit 0 on success).
This research preview uses the unofficial Kulikov2001 binary for 3237c14.
Use only trusted input. See notices/community/README.md for provenance.
END
  printf 'Rattle Lite source %s\nUnofficial compiler %s\n' "$source_rev" "$compiler_rev" >"$root/VERSION"
fi
(
  cd "$root"
  ./bin/rattle --help >"$work/help" 2>&1
  grep -Fq 'usage: rattle STEP' "$work/help"
  find . -type f ! -path ./SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum >SHA256SUMS
)
archive=$name.tar.gz
tar -C "$work" -cf - "$name" | gzip -1 >"$work/$archive"
mkdir "$work/check"
tar -xzf "$work/$archive" -C "$work/check"
(
  cd "$work/check/$name"
  sha256sum --quiet -c SHA256SUMS
  ./bin/rattle --help >"$work/extracted-help" 2>&1
  cmp "$work/help" "$work/extracted-help"
  test -x bin/rattle-bazel
  if $community; then
    test -x "$(./bin/rattle-lite runtime prepare)"
    ./bin/rattle-lite runtime parse rattle/bootstrap/parser/src/main.rt
  fi
)
(cd "$work" && sha256sum "$archive" >"$archive.sha256")
if [[ $work == "$destination" ]]; then
  echo "Fixture passed, no release published."
else
  ln "$work/$archive" "$destination/$archive" || cmp "$work/$archive" "$destination/$archive"
  ln "$work/$archive.sha256" "$destination/$archive.sha256" || cmp "$work/$archive.sha256" "$destination/$archive.sha256"
  echo "Ready: $destination/$archive"
fi
