#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Exercise the actual scheduling functions without bootstrapping a compiler.
set -euo pipefail
cd "$(dirname "$0")/.."
source bootstrap/steps.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
crates() { echo "a b c"; }
record() {
  mkdir "$work/active"
  echo "$*" >> "$work/actual"
  rmdir "$work/active"
}
source_step() { record "$3" "$4"; }
optimize_crate() { record "$3" "$4"; }
export RATTLE_LITE_JOBS=1
optimize compiler output -O3
{
  for crate in a b c; do
    for step in bodies interface codegen-interface; do echo "$crate $step"; done
  done
  for crate in a b c; do echo "$crate -O3"; done
} > "$work/expected"
diff "$work/expected" "$work/actual"
# Run with errexit active inside the failed build.
set +e
(set -e; source_step() { return 42; }; compile compiler output target)
status=$?
set -e
test "$status" = 42
