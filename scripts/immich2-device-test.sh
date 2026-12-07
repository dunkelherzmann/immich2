#!/usr/bin/env bash
# Server → phone on the emulator against the local Immich² test server (docs/design/two-way-sync.md §7):
# integration_test/immich2_server_to_phone_test.dart (check → download → second check → backup), then the gallery is
# read from outside: every file under DCIM/Immich2 with its folder, taken and modified dates, and each copy's bytes are compared
# with the original's.
#   scripts/immich2-device-test.sh             on the Mac's emulator, against the Mac's test server (Colima)
#   scripts/linux.sh scripts/immich2-device-test.sh   on the Linux worker's, against its own (immich2-test-server.sh)
# Test account and test media only (~/.local/share/immich2-test-server). It clears the debug app's data and earlier
# DCIM/Immich2 copies on the test emulator first, so each run starts from a phone without them.
# IMMICH2_PHASE: build    (scripts/linux.sh builds both APKs first under the "linux" slot; the emulator phase's builds
#                          are then incremental)
set -euo pipefail
. "$(dirname "$0")/env.sh"
if [ "${IMMICH2_PHASE:-}" = build ]; then
  set -a
  . "$HOME/.local/share/immich2-test-server/test-account.env"
  set +a
  cd "$IMMICH2_ROOT/mobile"
  flutter build apk --debug -t integration_test/immich2_server_to_phone_test.dart \
    --dart-define=IMMICH2_TEST_URL="$IMMICH2_TEST_URL" \
    --dart-define=IMMICH2_TEST_EMAIL="$IMMICH2_TEST_EMAIL" \
    --dart-define=IMMICH2_TEST_PASSWORD="$IMMICH2_TEST_PASSWORD"
  flutter build apk --debug
  exit 0
fi
if [ -z "${ANDROID_SERIAL:-}" ]; then
  exec "$IMMICH2_ROOT/scripts/emulator.sh" -- "$0" "$@"
fi
if [ "$IMMICH2_OS" = Linux ]; then
  # The Linux worker's own test server (same account and media, same 10.0.2.2:2284), stopped again afterwards.
  "$IMMICH2_ROOT/scripts/immich2-test-server.sh" up
  trap '"$IMMICH2_ROOT/scripts/immich2-test-server.sh" down >/dev/null' EXIT
fi
set -a
. "$HOME/.local/share/immich2-test-server/test-account.env"
set +a
pkg=com.herbertcisneros.immich2.debug
# WHO COMMAND...: Gradle and flutter test under the Mac's "mac" slot (env.sh's heavy() would skip it: emulator.sh's
# SLOT_HELD is set here); on Linux they just run: the build phase already built them under "linux", so these are
# incremental (scripts/linux.sh holds "emulator-linux" and "immich2-linux" now, not "linux").
build_slot() {
  local who=$1
  shift
  if [ "$IMMICH2_OS" = Darwin ]; then python3 "$SLOT" run mac --gb 8 --who "$who" -- "$@"; else "$@"; fi
}
cd "$IMMICH2_ROOT/mobile"

gallery() {
  for kind in images video; do
    adb shell content query --uri "content://media/external/$kind/media" \
      --projection _id:_display_name:relative_path:datetaken:date_modified \
      --where "\"relative_path LIKE 'DCIM/Immich2%'\"" 2>/dev/null || true
  done
}

for kind in images video; do
  adb shell content delete --uri "content://media/external/$kind/media" --where "\"relative_path LIKE 'DCIM/Immich2%'\"" || true
done
adb shell rm -rf /sdcard/DCIM/Immich2
if adb shell pm path "$pkg" >/dev/null 2>&1; then
  adb shell pm clear "$pkg" >/dev/null
else
  build_slot "immich2 build" flutter build apk --debug
  adb install -r build/app/outputs/flutter-apk/app-debug.apk
fi
# The permissions upstream asks for after login; flutter test reinstalls with -r, which keeps them.
for perm in READ_MEDIA_IMAGES READ_MEDIA_VIDEO ACCESS_MEDIA_LOCATION POST_NOTIFICATIONS; do
  adb shell pm grant "$pkg" "android.permission.$perm"
done
echo "gallery before:"; gallery

build_slot "immich2 device test" flutter test \
  integration_test/immich2_server_to_phone_test.dart -d "$ANDROID_SERIAL" \
  --dart-define=IMMICH2_TEST_URL="$IMMICH2_TEST_URL" \
  --dart-define=IMMICH2_TEST_EMAIL="$IMMICH2_TEST_EMAIL" \
  --dart-define=IMMICH2_TEST_PASSWORD="$IMMICH2_TEST_PASSWORD"

echo "gallery after:"; gallery

# Each saved copy, byte for byte, against the original uploaded to the test server (media/ has the test pictures).
copies=$(mktemp -d)
trap 'rm -rf "$copies"; [ "$IMMICH2_OS" != Linux ] || "$IMMICH2_ROOT/scripts/immich2-test-server.sh" down >/dev/null' EXIT
adb pull /sdcard/DCIM/Immich2 "$copies" >/dev/null
differ=0
while IFS= read -r copy; do
  original="$HOME/.local/share/immich2-test-server/media/$(basename "$copy")"
  if [ ! -f "$original" ]; then
    echo "copy: ${copy#"$copies"/} (no original in media/ to compare)"
  elif cmp -s "$copy" "$original"; then
    echo "copy: ${copy#"$copies"/} has the original's bytes"
  else
    echo "copy: ${copy#"$copies"/} DIFFERS from the original"; differ=1
  fi
done < <(find "$copies" -type f | sort)
exit $differ
