#!/usr/bin/env bash
# Immich² updating itself, on the Mac's test emulator against a local mock of GitHub's releases API
# (scripts/immich2_update_mock.py), so no real GitHub release is needed or made (SPECIFICATION.md, "Updating itself").
#   scripts/immich2-update-test.sh build                      the test APKs, in android/build/update-test/
#   scripts/emulator.sh -- scripts/immich2-update-test.sh run  the test (pictures in android/build/update-test/shots/)
# The APKs are release builds signed with Immich²'s own key that ask the mock (IMMICH2_UPDATE_URL), never GitHub:
# old.apk reports V-immich2, new.apk V-immich2.1 (V: upstream's version in android/pubspec.yaml), and foreign.apk is new.apk re-signed with a throwaway key.
# The run installs old.apk fresh and logs in to the test server: the check at start offers V-immich2.1 from the
# mock serving foreign.apk, which is refused; then the mock serves new.apk, Settings ▸ Check for updates offers it,
# and Android installs it over old.apk; the app is still signed in and says it's the newest.
# Test builds only: never copy these APKs to a phone in use or publish them.
set -euo pipefail
. "$(dirname "$0")/env.sh"
dir="$IMMICH2_ROOT/android/build/update-test"
port=8786
url="http://127.0.0.1:$port/repos/dunkelherzmann/immich2/releases/latest"

build() {
  mkdir -p "$dir"
  # build-android.sh writes a build that asks the mock to its own path, never immich2-release.apk.
  local built="$IMMICH2_ROOT/android/build/immich2-update-test.apk"
  IMMICH2_UPDATE_URL="$url" "$IMMICH2_ROOT/scripts/build-android.sh" --release
  mv "$built" "$dir/old.apk"
  IMMICH2_UPDATE_URL="$url" "$IMMICH2_ROOT/scripts/build-android.sh" --release --release-number 1
  mv "$built" "$dir/new.apk"
  # Proof the release check would refuse them.
  if python3 "$IMMICH2_ROOT/scripts/immich2_release_check.py" "$dir/new.apk" 2>/dev/null; then
    echo "update test: the release check passed a test build" >&2
    exit 1
  fi
  # foreign.apk: new.apk signed with a throwaway key made for this build and deleted after it.
  local tools key
  tools=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -n 1)
  key=$(mktemp -d)
  trap 'rm -rf "$key"' RETURN
  keytool -genkeypair -keystore "$key/k.p12" -storetype PKCS12 -alias t -keyalg RSA -keysize 2048 -validity 1 \
    -dname CN=foreign -storepass foreign-test >/dev/null 2>&1
  "$tools/apksigner" sign --ks "$key/k.p12" --ks-pass pass:foreign-test --out "$dir/foreign.apk" "$dir/new.apk"
  rm -f "$dir/foreign.apk.idsig"
  "$tools/aapt" dump badging "$dir/old.apk" | sed -n "s/^package: name='\([^']*\)'.*versionName='\([^']*\)'.*/old.apk: \1 \2/p"
  "$tools/aapt" dump badging "$dir/new.apk" | sed -n "s/^package: name='\([^']*\)'.*versionName='\([^']*\)'.*/new.apk: \1 \2/p"
}

IMMICH2_TEST_VERSION=$(sed -n 's/^version: \([0-9.]*\)+.*/\1/p' "$IMMICH2_ROOT/android/pubspec.yaml")
export IMMICH2_TEST_VERSION
mock_pid=
# mock APK [OPTION...]: the release answer waits 10 s, so the test can take pictures of the app checking.
mock() {
  [ -z "$mock_pid" ] || { kill "$mock_pid" 2>/dev/null || true; wait "$mock_pid" 2>/dev/null || true; }
  python3 "$IMMICH2_ROOT/scripts/immich2_update_mock.py" --port "$port" --tag "v$IMMICH2_TEST_VERSION-immich2.1" \
    --name "Immich2-$IMMICH2_TEST_VERSION-dnklhrzmnn.apk" --delay 10 --apk "$@" \
    2>>"$dir/mock.log" &
  mock_pid=$!
  sleep 1
}

run() {
  . "$IMMICH2_ROOT/scripts/immich2_adb.sh"
  [ -n "${ANDROID_SERIAL:-}" ] || { echo "update test: run it under scripts/emulator.sh" >&2; exit 2; }
  require_test_emulator
  for f in old new foreign; do
    [ -s "$dir/$f.apk" ] || { echo "update test: $dir/$f.apk is missing: scripts/immich2-update-test.sh build" >&2; exit 1; }
  done
  set -a
  . "$HOME/.local/share/immich2-test-server/test-account.env"
  set +a
  local shots="$dir/shots"
  rm -rf "$shots" "$dir/mock.log"
  trap '[ -z "$mock_pid" ] || kill "$mock_pid" 2>/dev/null; adb reverse --remove tcp:'"$port"' >/dev/null 2>&1 || true' EXIT
  adb reverse "tcp:$port" "tcp:$port" >/dev/null
  # A fresh copy that has never allowed installs from itself.
  install_fresh "$dir/old.apk" com.dnklhrzmnn.immich2
  mock "$dir/foreign.apk"
  python3 "$IMMICH2_ROOT/scripts/immich2_update_flow.py" refused "$shots"
  python3 "$IMMICH2_ROOT/scripts/immich2_update_flow.py" spanish "$shots"
  mock "$dir/new.apk" --rate 3000000  # about 35 s for the APK, to take pictures of the download
  python3 "$IMMICH2_ROOT/scripts/immich2_update_flow.py" update "$shots"
  python3 "$IMMICH2_ROOT/scripts/immich2_update_flow.py" newest "$shots"
  # The app asked only the mock, and only for the release and its APK.
  if grep -v -E '"GET /repos/dunkelherzmann/immich2/releases/latest HTTP|"GET /download/[^ ]+\.apk HTTP|^mock: v' \
      "$dir/mock.log"; then
    echo "update test: unexpected requests to the mock (above)" >&2
    exit 1
  fi
  echo "update test: passed (pictures in $shots)"
}

case "${1:-}" in
  build) build ;;
  run) run ;;
  *) echo "usage: scripts/immich2-update-test.sh build | run (under scripts/emulator.sh)" >&2; exit 2 ;;
esac
