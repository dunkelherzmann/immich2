#!/usr/bin/env bash
# Runs COMMAND with Immich²'s headless test emulator up, holding the Mac's shared "emulator" slot the whole time,
# then shuts down only this emulator (other projects' emulators and Gradle daemons are never touched).
#   scripts/emulator.sh -- COMMAND ...     e.g. scripts/emulator.sh -- scripts/screenshots.sh
# Inside COMMAND, ANDROID_SERIAL names the emulator. AVD: immich2-test (Android 36, Google APIs, arm64), made once.
set -euo pipefail
. "$(dirname "$0")/env.sh"
[ "${1:-}" = -- ] && shift
if [ -z "${SLOT_HELD:-}" ]; then
  exec env SLOT_HELD=1 python3 "$SLOT" run emulator --who "immich2 emulator" -- "$0" -- "$@"
fi
avd=immich2-test image="system-images;android-36;google_apis;arm64-v8a"
avdmanager list avd -c | grep -qx "$avd" || echo no | avdmanager create avd -n "$avd" -k "$image" -d pixel_8 >/dev/null
port=5584
mkdir -p "$IMMICH2_ROOT/mobile/build"
emulator -avd "$avd" -port $port -no-window -no-audio -no-boot-anim -no-snapshot >"$IMMICH2_ROOT/mobile/build/emulator.log" 2>&1 &
emu_pid=$!
export ANDROID_SERIAL=emulator-$port
trap 'adb -s $ANDROID_SERIAL emu kill >/dev/null 2>&1 || kill $emu_pid 2>/dev/null || true' EXIT
for _ in $(seq 1 120); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
  kill -0 $emu_pid 2>/dev/null || { tail -5 "$IMMICH2_ROOT/mobile/build/emulator.log" >&2; exit 1; }
  sleep 2
done
[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] || { echo "emulator: didn't boot" >&2; exit 1; }
echo "emulator: $ANDROID_SERIAL ready (Android $(adb shell getprop ro.build.version.release | tr -d '\r'))"
"$@"
