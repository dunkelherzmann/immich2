#!/usr/bin/env bash
# Spec §1 on the emulator: the official Immich app (v3.4.2) and Immich² go through the same tour of upstream's screens
# (scripts/immich2_parity.py), each screen in light and dark, against the local test server; then each pair is put
# side by side with the differences boxed in red (mobile/build/parity/pairs/, report.md). docs/design/parity.md
# says which differences are expected.
#   scripts/linux.sh scripts/emulator.sh -- scripts/immich2-parity-test.sh    on the Linux worker (it has PIL)
#   then: mc-exec linux --get '~/Projects/immich2/mobile/build/parity.tar' mobile/build/parity.tar
# Options, for writing tour steps: --only REGEX tours only the screens whose names match; --official tours only the
# official app (a step that stops leaves the screen's elements and picture in OUTDIR/missing/).
# The official APK is the v3.4.2 GitHub release's app-arm64-v8a-release.apk (Linux's x86_64 image runs arm64 apps),
# kept beside the test server (~/.local/share/immich2-test-server/official/), checked against GitHub's SHA-256.
# Immich² is built in release mode for the emulator's ABI (debug-signed: a test build only).
# IMMICH2_PHASE: build    (scripts/linux.sh builds first under the "linux" slot, then runs the tour under "emulator-linux")
set -euo pipefail
. "$(dirname "$0")/env.sh"
only=.* apps="app.alextran.immich com.herbertcisneros.immich2"
while [ $# -gt 0 ]; do
  case "$1" in
    --only) only=$2; shift 2 ;;
    --official) apps=app.alextran.immich; shift ;;
    *) echo "usage: immich2-parity-test.sh [--only REGEX] [--official]" >&2; exit 2 ;;
  esac
done
if [ "$IMMICH2_OS" = Linux ]; then platform=android-x64; else platform=android-arm64; fi
build() {
  (cd "$IMMICH2_ROOT/mobile"
   [ -f lib/generated/codegen_loader.g.dart ] || "$IMMICH2_ROOT/scripts/codegen.sh"
   flutter build apk --release --target-platform "$platform")
}
if [ "${IMMICH2_PHASE:-}" = build ]; then build; exit 0; fi
[ -n "${ANDROID_SERIAL:-}" ] || { echo "parity: run it under scripts/emulator.sh (see the top of this file)" >&2; exit 2; }
official="$HOME/.local/share/immich2-test-server/official/immich-v3.4.2-arm64-v8a-release.apk"
digest=bf8e9dd7248ffbdd3e063a9825720dccac6b2ed2a0fe34aeae2d019ba37d7667
[ -f "$official" ] || { echo "parity: $official is missing (the v3.4.2 release's app-arm64-v8a-release.apk)" >&2; exit 1; }
if command -v sha256sum >/dev/null; then sum=$(sha256sum "$official"); else sum=$(shasum -a 256 "$official"); fi
[ "${sum%% *}" = "$digest" ] || { echo "parity: $official isn't the v3.4.2 release (SHA-256 differs)" >&2; exit 1; }
if [ "$IMMICH2_OS" = Linux ]; then
  "$IMMICH2_ROOT/scripts/immich2-test-server.sh" up
  trap '"$IMMICH2_ROOT/scripts/immich2-test-server.sh" down >/dev/null' EXIT
fi
set -a
. "$HOME/.local/share/immich2-test-server/test-account.env"
set +a
[ "${IMMICH2_PHASE:-}" = run ] || build
cd "$IMMICH2_ROOT/mobile"
adb install -r "$official" >/dev/null
adb install -r build/app/outputs/flutter-apk/app-release.apk >/dev/null
out="$IMMICH2_ROOT/mobile/build/parity"
rm -rf "$out"
for pkg in $apps; do
  case $pkg in app.alextran.immich) dir=official ;; *) dir=immich2 ;; esac
  PARITY_ONLY=$only python3 "$IMMICH2_ROOT/scripts/immich2_parity.py" tour "$pkg" "$out/$dir"
done
[ -d "$out/immich2" ] && python3 "$IMMICH2_ROOT/scripts/immich2_parity.py" compare "$out/official" "$out/immich2" "$out/pairs"
(cd "$out" && tar cf ../parity.tar *)
missing=$(cat "$out"/*/missing.txt)
[ -z "$missing" ] || { echo "parity: screens not reached:"; echo "$missing"; exit 1; }
