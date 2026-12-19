#!/usr/bin/env bash
# Server → phone on the emulator against the local Immich² test server (docs/design/two-way-sync.md §7):
# integration_test/immich2_server_to_phone_test.dart (check → download → second check → backup), then the gallery is
# read from outside. Compare the seven DCIM paths and each copy's bytes with the server fixtures.
#   scripts/immich2-device-test.sh             on the Mac's emulator, against the Mac's test server (Colima)
#   scripts/linux.sh scripts/immich2-device-test.sh   on the Linux worker's, against its own (immich2-test-server.sh)
# Test account and test media only (~/.local/share/immich2-test-server). It clears the debug app's data and earlier
# byte-verified fixture copies on the test emulator first, so each run starts from a phone without them.
# IMMICH2_PHASE: build    (scripts/linux.sh builds both APKs first under the "linux" slot; the emulator phase's builds
#                          are then incremental)
set -euo pipefail
. "$(dirname "$0")/env.sh"
# Generated code from older sources (a checkout kept across an upstream merge) fails the build: regenerate first. It is
# a quick no-op when up to date, as in the run phase after the build phase and after emulator.sh's re-exec.
"$IMMICH2_ROOT/scripts/codegen.sh" --if-stale
if [ "${IMMICH2_PHASE:-}" = build ]; then
  set -a
  . "$HOME/.local/share/immich2-test-server/test-account.env"
  set +a
  cd "$IMMICH2_ROOT/android"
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
. "$(dirname "$0")/immich2_adb.sh"
require_test_emulator
readonly ANDROID_SERIAL
if [ "$IMMICH2_OS" = Linux ]; then
  # The Linux worker's own test server (same account and media, same 10.0.2.2:2284), stopped again afterwards.
  "$IMMICH2_ROOT/scripts/immich2-test-server.sh" up
  trap '"$IMMICH2_ROOT/scripts/immich2-test-server.sh" down >/dev/null' EXIT
fi
set -a
. "$HOME/.local/share/immich2-test-server/test-account.env"
set +a
[ "$IMMICH2_TEST_URL" = http://10.0.2.2:2284 ] && [ "$IMMICH2_TEST_EMAIL" = test@immich2.test ] || {
  echo "device test requires the local Immich² test account" >&2
  exit 1
}
pkg=com.dnklhrzmnn.immich2.debug
# WHO COMMAND...: Gradle and flutter test under the Mac's "mac" slot (env.sh's heavy() would skip it: emulator.sh's
# SLOT_HELD is set here); on Linux they just run: the build phase already built them under "linux", so these are
# incremental (scripts/linux.sh holds "emulator-linux" and "immich2-linux" now, not "linux").
build_slot() {
  local who=$1
  shift
  if [ "$IMMICH2_OS" = Darwin ]; then python3 "$SLOT" run mac --gb 8 --who "$who" -- "$@"; else "$@"; fi
}
cd "$IMMICH2_ROOT/android"

# Query only exact fixture paths. Never delete a directory or use a pattern for deletion.
# A previous build may have put the same fixtures one level deeper in DCIM/Immich2.
gallery() {
  require_test_emulator
  python3 - "$1" "$ANDROID_SERIAL" "$HOME/.local/share/immich2-test-server/media" <<'PYTHON'
import re
import shlex
import subprocess
import sys
import time
from pathlib import Path

mode, serial, media = sys.argv[1:]
expected = {
    'Trip/test-1.jpg', 'Trip/test-2.jpg', 'Trip/test-video.mp4',
    'Home_Garden/test-3.jpg', 'trip (2)/test-4.jpg', 'test-5.jpg', 'test-6.jpg',
}
current = {'DCIM/' + name for name in expected}
allowed = current | {'DCIM/Immich2/' + name for name in expected}


def adb(*args):
    return subprocess.check_output(['adb', '-s', serial, *args])


def fixtures():
    found = {}
    for kind in ('images', 'video'):
        base = f'content://media/external/{kind}/media'
        clauses = []
        for name in sorted(allowed):
            folder, file = name.rsplit('/', 1)
            if (kind == 'video') == file.endswith('.mp4'):
                clauses.append(f"(relative_path='{folder}/' AND _display_name='{file}')")
        query = ('content query --uri ' + base + ' --projection _id:relative_path:_display_name'
                 + ' --where ' + shlex.quote(' OR '.join(clauses)))
        # On cold boots MediaStore may start before external_primary is mounted.
        for attempt in range(16):
            rows = adb('shell', query).decode().strip()
            if rows or attempt == 15:
                break
            time.sleep(1)
        if rows == 'No result found.':
            continue
        if not rows:
            sys.exit('Empty response from MediaStore')
        for row in rows.splitlines():
            match = re.fullmatch(r'Row: [0-9]+ _id=([0-9]+), relative_path=(.+/), _display_name=(.+)', row)
            if not match:
                sys.exit('Unexpected response from MediaStore')
            item_id, folder, file = match.groups()
            name = folder + file
            if name not in allowed or name in found:
                sys.exit('Ambiguous fixture path in MediaStore')
            found[name] = f'{base}/{item_id}'
    return found


def verify(name, uri):
    original = (Path(media) / Path(name).name).read_bytes()
    if not original or adb('exec-out', 'content read --uri ' + uri) != original:
        sys.exit(f'Refusing to touch {name}: bytes differ from the test fixture')


copies = fixtures()
for name, uri in copies.items():
    verify(name, uri)

if mode == 'reset':
    for name, uri in copies.items():
        verify(name, uri)
        adb('shell', 'content delete --uri ' + uri)
    if fixtures():
        sys.exit('Could not remove earlier test copies')
elif mode == 'verify':
    if set(copies) != current:
        sys.exit(f'Missing: {sorted(current - copies.keys())}, unexpected: {sorted(copies.keys() - current)}')
    print('All seven DCIM copies have the expected paths and original bytes')
else:
    sys.exit('Unknown gallery action')
PYTHON
}

gallery reset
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

build_slot "immich2 device test" flutter test \
  integration_test/immich2_server_to_phone_test.dart -d "$ANDROID_SERIAL" \
  --dart-define=IMMICH2_TEST_URL="$IMMICH2_TEST_URL" \
  --dart-define=IMMICH2_TEST_EMAIL="$IMMICH2_TEST_EMAIL" \
  --dart-define=IMMICH2_TEST_PASSWORD="$IMMICH2_TEST_PASSWORD"

gallery verify
