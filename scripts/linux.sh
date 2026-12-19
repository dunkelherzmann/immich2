#!/usr/bin/env bash
# Runs one of the repo's scripts on the Linux worker instead of the Mac, through Master Control, so the Mac keeps only
# what needs the Mac (the emulator). The worker gets this checkout as it is: HEAD (a git bundle of the commits after
# upstream's tag), the uncommitted changes and the new files, in ~/Projects/immich2 there (a clone of upstream's
# v3.4.2 tag, like the Mac's; its generated code stays between runs, as here).
#   scripts/linux.sh scripts/check.sh                      name check + flutter test on Linux
#   scripts/linux.sh scripts/build-android.sh [--codegen]  debug APK on Linux
#   scripts/linux.sh --get-apk scripts/build-android.sh    …and copy it to android/build/app-debug-linux.apk here
#   scripts/linux.sh --get-apk scripts/build-android.sh --release    …the release APK, to android/build/immich2-release.apk
#   scripts/linux.sh scripts/immich2-device-test.sh       the emulator test on Linux's x86_64 emulator and test server
# Slots: "immich2-linux" for the whole run, since every run replaces the one checkout there; and "linux", the worker's
# build slot, while anything builds. Scripts that start the emulator run in two phases: the checkout is sent and the
# script builds (IMMICH2_PHASE=build) under "linux"; then "linux" is let go and the emulator and the tests run
# (IMMICH2_PHASE=run) under "emulator-linux" alone, shared with HDM's runs there. Holding "linux" for a 40-55 minute
# emulator run kept every other project's check waiting (2026-12-07); leaving it out altogether let the emulator run's
# Gradle and flutter builds compete with them unannounced. Exits with the script's status; its full log (both phases)
# is copied to android/build/linux-run.log here. Toolchain there (scripts/env.sh): the Flutter android/mise.toml pins, in ~/.local/share/flutter,
# OpenJDK 21, the Android SDK in ~/Android/Sdk, Rust from rustup (rust-toolchain.toml's channel).
set -euo pipefail
. "$(dirname "$0")/env.sh"
if [ "$IMMICH2_OS" != Darwin ]; then
  echo "linux.sh: run it on the Mac; it runs the script on the Linux worker" >&2
  exit 2
fi
get_apk=
if [ "${1:-}" = --get-apk ]; then
  get_apk=1
  shift
fi
case "${1:-}" in
  scripts/*.sh) ;;
  *) echo "usage: scripts/linux.sh [--get-apk] scripts/SCRIPT.sh [ARGS...]" >&2; exit 2 ;;
esac
emulator_run=
case "$1" in
  scripts/emulator.sh | scripts/immich2-device-test.sh | scripts/emulator-stop-test.sh) emulator_run=1 ;;
esac
if [ -z "${CHECKOUT_SLOT_HELD:-}" ]; then
  exec env CHECKOUT_SLOT_HELD=1 python3 "$SLOT" run immich2-linux --who "immich2 linux $(basename "$1")" -- \
    "$0" ${get_apk:+--get-apk} "$@"
fi
if [ -n "$emulator_run" ] && [ -z "${LINUX_PHASE:-}" ]; then
  env LINUX_PHASE=build python3 "$SLOT" run linux --who "immich2 linux $(basename "$1") build" -- \
    "$0" ${get_apk:+--get-apk} "$@" || exit $?
  exec env LINUX_PHASE=run python3 "$SLOT" run emulator-linux --who "immich2 $(basename "$1") on linux" -- \
    "$0" ${get_apk:+--get-apk} "$@"
fi
if [ -z "$emulator_run" ] && [ -z "${SLOT_HELD:-}" ]; then
  exec env SLOT_HELD=1 python3 "$SLOT" run linux --who "immich2 linux $(basename "$1")" -- "$0" ${get_apk:+--get-apk} "$@"
fi
phase=${LINUX_PHASE:-}

repo='~/Projects/immich2'
git=(git -C "$IMMICH2_ROOT")
# Upstream's v3.4.2 tag, which the checkout there already has: the bundle carries only our commits above it.
base=$("${git[@]}" rev-parse 'v3.4.2^{commit}')
args=$(printf '%q ' "$@")
log="$IMMICH2_ROOT/android/build/linux-run.log"
mkdir -p "$IMMICH2_ROOT/android/build"
# The emulator phase runs on the checkout and builds the build phase left there (immich2-linux is held across both).
if [ "$phase" = run ]; then
  set +e
  mc-exec linux --cwd "$repo" "IMMICH2_PHASE=run $args >>android/build/linux-run.log 2>&1"
  status=$?
  set -e
  mc-exec linux --get "$repo/android/build/linux-run.log" "$log" >/dev/null || true
  tail -n 15 "$log" 2>/dev/null || true
  echo "linux: $1 exited $status (log: android/build/linux-run.log)"
  exit $status
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

: >"$work/head.bundle"
if [ "$("${git[@]}" rev-parse HEAD)" != "$base" ]; then
  "${git[@]}" bundle create -q "$work/head.bundle" "$base..HEAD"
fi
"${git[@]}" diff --binary HEAD >"$work/changes.diff"
(cd "$IMMICH2_ROOT" && git ls-files -z --others --exclude-standard |
  COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata --null -T - -cf "$work/new.tar")
for f in head.bundle changes.diff new.tar; do
  mc-exec linux --put "$work/$f" "$repo/.git/immich2-$f" >/dev/null
done

# There: drop the last run's changes and new files (tracked and untracked only; ignored generated code stays), go to
# this HEAD, put this checkout's changes on it.
mc-exec linux --cwd "$repo" "set -e
git checkout -q -f --detach
git clean -fdq
if [ -s .git/immich2-head.bundle ]; then
  git fetch -q .git/immich2-head.bundle HEAD
  git checkout -q -f --detach FETCH_HEAD
else
  git checkout -q -f --detach $base
fi
[ ! -s .git/immich2-changes.diff ] || git apply --binary .git/immich2-changes.diff
tar xf .git/immich2-new.tar
echo \"linux: at \$(git rev-parse --short HEAD)\$(git diff --quiet HEAD || echo ' with changes')\""

set +e
mc-exec linux --cwd "$repo" "mkdir -p android/build && ${phase:+IMMICH2_PHASE=$phase }$args >android/build/linux-run.log 2>&1"
status=$?
set -e
mc-exec linux --get "$repo/android/build/linux-run.log" "$log" >/dev/null || true
if [ "$phase" = build ]; then
  [ $status = 0 ] || { tail -n 15 "$log" 2>/dev/null || true; echo "linux: $1's build phase exited $status (log: android/build/linux-run.log)"; }
  exit $status
fi
tail -n 15 "$log" 2>/dev/null || true
if [ -n "$get_apk" ] && [ $status = 0 ]; then
  case " $* " in
    *" --release "*) from=android/build/immich2-release.apk to=android/build/immich2-release.apk ;;
    *) from=android/build/app/outputs/flutter-apk/app-debug.apk to=android/build/app-debug-linux.apk ;;
  esac
  mc-exec linux --get "$repo/$from" "$IMMICH2_ROOT/$to" >/dev/null
  echo "linux: APK in $to"
fi
echo "linux: $1 exited $status (log: android/build/linux-run.log)"
exit $status
