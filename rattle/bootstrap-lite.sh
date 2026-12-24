#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
if [[ ${RATTLE_LAZY:-} == 1 ]]; then
  source "$(dirname "$0")/bootstrap/resources.sh"
  lazy_resources
else
  export RATTLE_LITE_JOBS=1 JOBS=1 CARGO_BUILD_JOBS=1
fi
if [[ ${1:-} == --fresh ]]; then export RATTLE_FRESH=1; shift; fi
exec "$(dirname "$0")/bootstrap.sh" "$@"
