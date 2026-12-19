#!/usr/bin/env bash
# The checks before a merge: the Immich² name rule (and its self-test), the upstream merge script's test, then Flutter's unit tests and a debug APK build.
#   scripts/check.sh           name check + flutter test + debug APK (under the "mac" slot)
#   scripts/check.sh --quick   name check only
set -euo pipefail
. "$(dirname "$0")/env.sh"
cd "$IMMICH2_ROOT"
python3 scripts/immich2_name.py --test
python3 scripts/immich2_release_check.py --test
bash scripts/immich2-upstream-merge-test.sh
python3 scripts/immich2_name.py check
[ "${1:-}" = --quick ] && exit 0
scripts/codegen.sh --if-stale  # regenerates when its inputs changed since the last run (the stamp holds their hash)
cd android
heavy 6 "immich2 flutter test" -- flutter test --reporter=compact
cd "$IMMICH2_ROOT"
scripts/build-android.sh
test -s android/build/app/outputs/flutter-apk/app-debug.apk
echo "android: passed (Flutter unit tests and debug APK)"
