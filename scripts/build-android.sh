#!/usr/bin/env bash
# Builds the Immich² debug APK (applicationId com.herbertcisneros.immich2.debug, beside the official app).
# Takes the Mac's "mac" slot for the Gradle build (shared with HDM's workers; never run `./gradlew --stop`); on Linux
# through scripts/linux.sh.
#   scripts/build-android.sh            codegen if needed, then the debug APK
#   scripts/build-android.sh --codegen  regenerate everything first (after changing i18n, drift, pigeon or routes)
set -euo pipefail
. "$(dirname "$0")/env.sh"
cd "$IMMICH2_ROOT"
if [ "${1:-}" = --codegen ] || [ ! -f mobile/lib/generated/codegen_loader.g.dart ] || [ ! -d mobile/generated/openapi ]; then
  scripts/codegen.sh
fi
python3 scripts/immich2_name.py check
cd mobile
heavy 8 "immich2 build" -- flutter build apk --debug
