#!/usr/bin/env bash
# install_fresh (scripts/immich2_adb.sh) over a copy signed with another key: it must end with the new copy installed.
# Signs a copy of an Immich² APK with two throwaway keys made here, installs the first, then install_fresh the second.
#   scripts/emulator.sh -- scripts/immich2-reinstall-test.sh [APK]    APK: any Immich² APK for the emulator's ABI
#                                                                       (default: the release build in android/build/app)
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/immich2_adb.sh"
[ -n "${ANDROID_SERIAL:-}" ] || { echo "reinstall test: run it under scripts/emulator.sh" >&2; exit 2; }
require_test_emulator
readonly ANDROID_SERIAL
apk=${1:-$IMMICH2_ROOT/android/build/app/outputs/flutter-apk/app-release.apk}
[ -f "$apk" ] || { echo "reinstall test: $apk is missing" >&2; exit 2; }
pkg=com.dnklhrzmnn.immich2
tools=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -n 1)
work=$(mktemp -d)
trap 'rm -rf "$work"; adb uninstall "$pkg" >/dev/null 2>&1 || true' EXIT
export TEST_KEY_PASS=throwaway-test-key
for k in a b; do
  keytool -genkeypair -keystore "$work/$k.jks" -storetype PKCS12 -alias "$k" -keyalg RSA -keysize 2048 -validity 1 \
    -dname "CN=immich2 reinstall test $k" -storepass:env TEST_KEY_PASS -keypass:env TEST_KEY_PASS 2>/dev/null
  "$tools/apksigner" sign --ks "$work/$k.jks" --ks-pass env:TEST_KEY_PASS --out "$work/$k.apk" "$apk"
done
signer() { "$tools/apksigner" verify --print-certs "$1" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p'; }
installed_signer() {
  local path
  path=$(adb shell pm path "$pkg" | sed -n 's/^package://p' | head -n 1 | tr -d '\r')
  adb pull "$path" "$work/installed.apk" >/dev/null
  signer "$work/installed.apk"
}
adb uninstall "$pkg" >/dev/null 2>&1 || true
adb install "$work/a.apk" >/dev/null
[ "$(installed_signer)" = "$(signer "$work/a.apk")" ] || { echo "reinstall test: setup failed (key a not installed)" >&2; exit 1; }
if ! install_fresh "$work/b.apk" "$pkg"; then
  echo "reinstall test: FAIL, install_fresh refused a copy signed with another key"
  exit 1
fi
[ "$(installed_signer)" = "$(signer "$work/b.apk")" ] || { echo "reinstall test: FAIL, key b's copy is not the one installed"; exit 1; }
echo "reinstall test: PASS, install_fresh replaced a copy signed with another key"
