#!/usr/bin/env bash
# Runs COMMAND with Immich²'s headless test emulator up, then shuts down only this emulator (other projects'
# emulators and Gradle daemons are never touched).
#   scripts/emulator.sh -- COMMAND ...     e.g. scripts/emulator.sh -- scripts/screenshots.sh
#   scripts/linux.sh scripts/emulator.sh -- COMMAND ...   the same on the Linux worker
# Inside COMMAND, ANDROID_SERIAL names the emulator. AVD: immich2-test (Android 36, Google APIs, Pixel 8), made once:
# arm64 on the Mac, x86_64 with KVM on Linux. On the Mac it holds the shared "emulator" slot the whole time; on Linux
# scripts/linux.sh holds the Mac's "emulator-linux" slot (HDM's runs there take it too).
# IMMICH2_PHASE=build (scripts/linux.sh's first phase, under the "linux" slot): no emulator; COMMAND runs only if it is
# a script with a build phase of its own (a "# IMMICH2_PHASE: build" line), with no ANDROID_SERIAL.
set -euo pipefail
. "$(dirname "$0")/env.sh"
[ "${1:-}" = -- ] && shift
if [ "${IMMICH2_PHASE:-}" = build ]; then
  if [ -f "${1:-}" ] && grep -q '^# IMMICH2_PHASE: build' "$1"; then exec "$@"; fi
  exit 0
fi
if [ "$IMMICH2_OS" = Darwin ]; then
  if [ -z "${SLOT_HELD:-}" ]; then
    exec env SLOT_HELD=1 python3 "$SLOT" run emulator --who "immich2 emulator" -- "$0" -- "$@"
  fi
  abi=arm64-v8a gpu=()
else
  # SwiftShader needs no display. Runs started through Master Control have no DISPLAY or WAYLAND_DISPLAY, so
  # "-gpu host" fails to start ("Failed to open display"), and under Xvfb it falls back to llvmpipe: 46 s to boot,
  # against SwiftShader's 30 s (2026-12-18). The default renderer here (lavapipe + swangle; "-gpu guest" falls back
  # to it) dies with SIGILL in emulator 37.3.10 once the app draws: gfxstream's framebuffer-invalidate decoder traps
  # on a zero attachment count (canary 37.4.2 survives it).
  abi=x86_64 gpu=(-gpu swiftshader_indirect)
  [ -r /dev/kvm ] && [ -w /dev/kvm ] || { echo "emulator: $(id -un) can't use /dev/kvm (needs the kvm group or its ACL)" >&2; exit 1; }
fi
avd=immich2-test image="system-images;android-36;google_apis;$abi"
[ -d "$ANDROID_HOME/system-images/android-36/google_apis/$abi" ] || { echo "emulator: $image isn't installed" >&2; exit 1; }
avdmanager list avd -c | grep -qx "$avd" || echo no | avdmanager create avd -n "$avd" -k "$image" -d pixel_8 >/dev/null
port=5584
export ANDROID_SERIAL=emulator-$port
mkdir -p "$IMMICH2_ROOT/android/build"
# Every stop flushes the phone's disk first ("sync"), then shuts the emulator down. Killing it outright loses what the
# phone wrote in its last seconds, though the server may already have been told: an Immich sync it acknowledged, then
# lost, is never sent again (bugs.md, the deleted photo still listed).
emulator_listed() { adb devices | awk -v s="$ANDROID_SERIAL" '$1 == s { found = 1 } END { exit !found }'; }
stop_emulator() {
  adb -s "$ANDROID_SERIAL" shell sync >/dev/null 2>&1 || true
  adb -s "$ANDROID_SERIAL" emu kill >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do emulator_listed || return 0; sleep 1; done
}
# One left running by a run that was killed (its guard below normally stops it): stopped the same way first.
if emulator_listed; then stop_emulator; fi
# detach COMMAND...: runs COMMAND in a session of its own, out of reach of a signal sent to this run's process group
# (stopping a task kills the whole group, the emulator with it).
detach() { python3 -c 'import os, sys; os.setsid(); os.execvp(sys.argv[1], sys.argv[1:])' "$@"; }
detach emulator -avd "$avd" -port $port ${gpu[@]+"${gpu[@]}"} -no-window -no-audio -no-boot-anim -no-snapshot \
  >"$IMMICH2_ROOT/android/build/emulator.log" 2>&1 &
emu_pid=$!
# The guard: if this run is killed before its trap can stop the emulator, it stops it (flushed) once the run is gone.
running="$IMMICH2_ROOT/android/build/emulator.running.$$"
: >"$running"
detach bash -c 'while kill -0 "$1" 2>/dev/null; do sleep 1; done
  [ -e "$2" ] || exit 0
  rm -f "$2"; adb -s "$3" shell sync; adb -s "$3" emu kill' guard $$ "$running" "$ANDROID_SERIAL" >/dev/null 2>&1 &
trap 'stop_emulator; kill $emu_pid 2>/dev/null || true; rm -f "$running"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
for _ in $(seq 1 120); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
  kill -0 $emu_pid 2>/dev/null || { tail -5 "$IMMICH2_ROOT/android/build/emulator.log" >&2; exit 1; }
  sleep 2
done
[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] || { echo "emulator: didn't boot" >&2; exit 1; }
echo "emulator: $ANDROID_SERIAL ready (Android $(adb shell getprop ro.build.version.release | tr -d '\r'))"
"$@"
