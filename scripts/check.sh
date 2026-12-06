#!/usr/bin/env bash
# The checks before a merge: the Immich² name rule (and its self-test), then upstream's mobile unit tests.
#   scripts/check.sh           name check + flutter test (under the "mac" slot)
#   scripts/check.sh --quick   name check only
set -euo pipefail
. "$(dirname "$0")/env.sh"
cd "$IMMICH2_ROOT"
python3 scripts/immich2_name.py --test
python3 scripts/immich2_name.py check
[ "${1:-}" = --quick ] && exit 0
[ -f mobile/lib/generated/codegen_loader.g.dart ] || scripts/codegen.sh
cd mobile
python3 "$SLOT" run mac --gb 6 --who "immich2 flutter test" -- flutter test --reporter=compact
