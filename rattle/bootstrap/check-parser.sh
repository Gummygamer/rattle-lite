#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
parser=$(./rattle-lazy parse --prepare)
expect() {
  local status=0
  printf '%s\n' "$2" | timeout 15 "$parser" || status=$?
  [[ $status == "$1" ]] || { echo "Expected $1, got $status for $2" >&2; exit 1; }
}
expect 0 'fn main() -> u8 { 3 }'
expect 1 'fn main( {'
expect 1 'fn main() -> u8 { let = ; }'
expect 0 'fn main() -> u8 { unknown_name }'
expect 2 $'\xff'
./rattle-lazy parse bootstrap/parser/src/main.rt
