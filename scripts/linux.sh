#!/usr/bin/env bash
# Runs one of the repo's scripts on the Linux worker instead of the Mac, through Master Control, so the Mac keeps only
# what needs the Mac (the emulator). The worker gets this checkout as it is: HEAD (a git bundle of the commits after
# upstream's tag), the uncommitted changes and the new files, in ~/Projects/immich2 there (a clone of upstream's
# v3.4.2 tag, like the Mac's; its generated code stays between runs, as here).
#   scripts/linux.sh scripts/check.sh                      name check + flutter test on Linux
#   scripts/linux.sh scripts/build-android.sh [--codegen]  debug APK on Linux
#   scripts/linux.sh --get-apk scripts/build-android.sh    …and copy it to mobile/build/app-debug-linux.apk here
#   scripts/linux.sh scripts/immich2-device-test.sh       the emulator test on Linux's x86_64 emulator and test server
# Slots, taken in this order and held for the whole run: "emulator-linux" (shared with HDM's runs there) for the scripts
# that start the emulator; "immich2-linux", since every run here replaces the one checkout there; and "linux", the
# worker's build slot, for every other script. Emulator runs leave "linux" free, like HDM's: one held it 20+ minutes
# with three other projects' checks waiting (2026-12-07). Exits with the script's status; its full log is copied to
# mobile/build/linux-run.log here. Toolchain there (scripts/env.sh): Flutter 3.47.2 in ~/.local/share/flutter,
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
case "$1" in
  scripts/emulator.sh | scripts/immich2-device-test.sh)
    if [ -z "${EMULATOR_SLOT_HELD:-}" ]; then
      exec env EMULATOR_SLOT_HELD=1 python3 "$SLOT" run emulator-linux --who "immich2 $(basename "$1") on linux" -- \
        "$0" ${get_apk:+--get-apk} "$@"
    fi ;;
esac
if [ -z "${CHECKOUT_SLOT_HELD:-}" ]; then
  exec env CHECKOUT_SLOT_HELD=1 python3 "$SLOT" run immich2-linux --who "immich2 linux $(basename "$1")" -- \
    "$0" ${get_apk:+--get-apk} "$@"
fi
if [ -z "${EMULATOR_SLOT_HELD:-}" ] && [ -z "${SLOT_HELD:-}" ]; then
  exec env SLOT_HELD=1 python3 "$SLOT" run linux --who "immich2 linux $(basename "$1")" -- "$0" ${get_apk:+--get-apk} "$@"
fi

repo='~/Projects/immich2'
git=(git -C "$IMMICH2_ROOT")
# Upstream's tag: the shallow clone's only boundary (shared by every worktree).
base=$(head -1 "$("${git[@]}" rev-parse --path-format=absolute --git-common-dir)/shallow")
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

args=$(printf '%q ' "$@")
set +e
mc-exec linux --cwd "$repo" "mkdir -p mobile/build && $args >mobile/build/linux-run.log 2>&1"
status=$?
set -e
mkdir -p "$IMMICH2_ROOT/mobile/build"
mc-exec linux --get "$repo/mobile/build/linux-run.log" "$IMMICH2_ROOT/mobile/build/linux-run.log" >/dev/null || true
tail -n 15 "$IMMICH2_ROOT/mobile/build/linux-run.log" 2>/dev/null || true
if [ -n "$get_apk" ] && [ $status = 0 ]; then
  mc-exec linux --get "$repo/mobile/build/app/outputs/flutter-apk/app-debug.apk" \
    "$IMMICH2_ROOT/mobile/build/app-debug-linux.apk" >/dev/null
  echo "linux: APK in mobile/build/app-debug-linux.apk"
fi
echo "linux: $1 exited $status (log: mobile/build/linux-run.log)"
exit $status
