#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
export RATTLE_LITE_JOBS=1 JOBS=1 CARGO_BUILD_JOBS=1
if [[ ${1:-} == --fresh ]]; then export RATTLE_FRESH=1; shift; fi
exec "$(dirname "$0")/bootstrap.sh" "$@"
