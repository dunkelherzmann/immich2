#!/usr/bin/env bash
# Builds an Immich² APK. Takes the Mac's "mac" slot for the Gradle build (shared with HDM's workers; never run
# `./gradlew --stop`); on Linux through scripts/linux.sh.
#   scripts/build-android.sh            codegen if its inputs changed, then the debug APK (com.dnklhrzmnn.immich2.debug)
#   scripts/build-android.sh --codegen  regenerate everything first (after changing i18n, drift, pigeon or routes)
#   scripts/build-android.sh --release  the arm64 release APK (com.dnklhrzmnn.immich2), signed with Immich²'s own
#                                       key: android/build/immich2-release.apk (docs/design/release.md), built from
#                                       a checkout of HEAD outside the home folder (IMMICH2_RELEASE_TREE)
#   scripts/build-android.sh --release --release-number 2   the same, reporting 3.4.3-immich2.2: the number of the
#                                       release it is built for (tag v3.4.3-immich2.2); none for v3.4.3-immich2
#   IMMICH2_UPDATE_URL=URL scripts/build-android.sh --release   a test build that asks URL, not GitHub, for updates
#                                       (scripts/immich2-update-test.sh), written to android/build/immich2-update-test.apk
#                                       so it never stands where a release APK goes; never published
# The release key stays outside the repo, in $IMMICH2_KEY_DIR (default ~/.local/share/immich2-release): key.jks and
# key.env (IMMICH2_KEY_ALIAS, IMMICH2_STORE_PASSWORD, IMMICH2_KEY_PASSWORD). The passwords reach Gradle through its
# environment, never argv or a file in the repo.
set -euo pipefail
. "$(dirname "$0")/env.sh"
cd "$IMMICH2_ROOT"
codegen= release=
while [ $# -gt 0 ]; do
  case "$1" in
    --codegen) codegen=1 ;;
    --release) release=1 ;;
    --release-number)
      case "${2:-}" in
        [1-9] | [1-9][0-9] | [1-9][0-9][0-9]) export IMMICH2_RELEASE_NUMBER="$2" ;;
        *) echo "build-android: --release-number takes a number from 1 to 999" >&2; exit 2 ;;
      esac
      shift ;;
    *) echo "usage: scripts/build-android.sh [--codegen] [--release [--release-number N]]" >&2; exit 2 ;;
  esac
  shift
done
if [ -n "$codegen" ]; then scripts/codegen.sh; else scripts/codegen.sh --if-stale; fi
python3 scripts/immich2_name.py check
cd android

if [ -z "$release" ]; then
  heavy 8 "immich2 build" -- flutter build apk --debug
  exit 0
fi

# Hold the slot from key setup through verification and copying. Otherwise one queued
# release can lose its symlink when the preceding release exits.
if [ "$IMMICH2_OS" = Darwin ] && [ -z "${SLOT_HELD:-}" ] && [ -f "$SLOT" ]; then
  exec python3 "$SLOT" run mac --gb 8 --who "immich2 release build" -- \
    env SLOT_HELD=mac "$IMMICH2_ROOT/scripts/build-android.sh" --release \
    ${IMMICH2_RELEASE_NUMBER:+--release-number "$IMMICH2_RELEASE_NUMBER"}
fi

# The compiled Dart names its plugin registrant (android/.dart_tool/flutter_build/dart_plugin_registrant.dart) by its
# file:// path, and Flutter's Gradle plugin never passes a multi-root file system on to flutter assemble. So a
# release is built from a checkout of HEAD outside the home folder (IMMICH2_RELEASE_TREE, kept between builds), and the
# APK is copied back here. It builds committed code only: a checkout with changes is refused.
tree="${IMMICH2_RELEASE_TREE:-$([ "$IMMICH2_OS" = Darwin ] && echo /Users/Shared/immich2-release || echo /var/tmp/immich2-release)}"
if [ -z "${IMMICH2_UPDATE_URL:-}" ] && [ -z "${IMMICH2_IN_RELEASE_TREE:-}" ]; then
  case "$tree" in /*) ;; *) echo "release: IMMICH2_RELEASE_TREE $tree is not an absolute path" >&2; exit 1 ;; esac
  case "$tree/" in "$HOME"/*) echo "release: IMMICH2_RELEASE_TREE $tree is inside the home folder" >&2; exit 1 ;; esac
  [ -z "$(git -C "$IMMICH2_ROOT" status --porcelain)" ] || {
    echo "release: $IMMICH2_ROOT has uncommitted changes; a release builds HEAD only" >&2
    exit 1
  }
  head=$(git -C "$IMMICH2_ROOT" rev-parse HEAD)
  # A tree deleted since (/var/tmp is cleaned) is still registered: forget it, or worktree add refuses the path.
  git -C "$IMMICH2_ROOT" worktree prune
  if [ -e "$tree/.git" ]; then
    git -C "$tree" checkout -q --detach --force "$head"
  else
    git -C "$IMMICH2_ROOT" worktree add -q --detach "$tree" "$head"
  fi
  # A failed build must not leave the last release's APK where the next one is picked up.
  rm -f build/immich2-release.apk
  IMMICH2_IN_RELEASE_TREE=1 "$tree/scripts/build-android.sh" --release \
    ${IMMICH2_RELEASE_NUMBER:+--release-number "$IMMICH2_RELEASE_NUMBER"}
  mkdir -p build
  cp "$tree/android/build/immich2-release.apk" build/immich2-release.apk
  echo "release: built from $tree at $head, copied to android/build/immich2-release.apk"
  exit 0
fi

key_dir="${IMMICH2_KEY_DIR:-$HOME/.local/share/immich2-release}"
[ -s "$key_dir/key.jks" ] && [ -s "$key_dir/key.env" ] || {
  echo "release: no signing key in $key_dir (key.jks, key.env): see docs/design/release.md" >&2
  exit 1
}
# key.env holds NAME=VALUE lines; read them as data, not as shell.
while IFS='=' read -r name value; do
  case "$name" in
    IMMICH2_KEY_ALIAS) export ALIAS="$value" ;;
    IMMICH2_STORE_PASSWORD) export ANDROID_STORE_PASSWORD="$value" ;;
    IMMICH2_KEY_PASSWORD) export ANDROID_KEY_PASSWORD="$value" ;;
  esac
done <"$key_dir/key.env"
[ -n "${ALIAS:-}" ] && [ -n "${ANDROID_STORE_PASSWORD:-}" ] && [ -n "${ANDROID_KEY_PASSWORD:-}" ] || {
  echo "release: $key_dir/key.env lacks IMMICH2_KEY_ALIAS, IMMICH2_STORE_PASSWORD or IMMICH2_KEY_PASSWORD" >&2
  exit 1
}
# Upstream's build.gradle signs a release with ../key.jks (android/android/key.jks, git-ignored) and falls back to the
# debug key when it is missing: link the key there for this build only.
link=android/key.jks
if [ -e "$link" ] || [ -L "$link" ]; then
  [ "$(readlink "$link")" = "$key_dir/key.jks" ] || { echo "release: $PWD/$link exists and is not our link; move it away" >&2; exit 1; }
fi
ln -sf "$key_dir/key.jks" "$link"
trap 'rm -f "$IMMICH2_ROOT/android/android/key.jks"' EXIT
defines=()
[ -z "${IMMICH2_UPDATE_URL:-}" ] || defines=(--dart-define="IMMICH2_UPDATE_URL=$IMMICH2_UPDATE_URL")
flutter build apk --release --target-platform android-arm64 ${defines[@]+"${defines[@]}"}
rm -f "$link"

apk=build/app/outputs/flutter-apk/app-release.apk
# Fail unless the APK carries our certificate (not upstream's debug-key fallback).
apksigner=$(ls -d "$ANDROID_HOME"/build-tools/*/apksigner | sort -V | tail -n 1)
want=$(keytool -exportcert -keystore "$key_dir/key.jks" -alias "$ALIAS" -storepass:env ANDROID_STORE_PASSWORD |
  python3 -c 'import hashlib,sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())')
got=$("$apksigner" verify --print-certs "$apk" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')
[ -n "$got" ] && [ "$got" = "$want" ] || {
  echo "release: $apk is not signed with the key in $key_dir (signer ${got:-none}, key $want)" >&2
  exit 1
}
if [ -n "${IMMICH2_UPDATE_URL:-}" ]; then
  out=build/immich2-update-test.apk
else
  out=build/immich2-release.apk
  # A release APK must ask GitHub for updates, not a mock (scripts/immich2_release_check.py).
  rm -f "$out"
  python3 "$IMMICH2_ROOT/scripts/immich2_release_check.py" "$apk"
fi
cp "$apk" "$out"
aapt=$(ls -d "$ANDROID_HOME"/build-tools/*/aapt | sort -V | tail -n 1)
"$aapt" dump badging "$out" | sed -n "s/^package: name='\([^']*\)' versionCode='\([^']*\)' versionName='\([^']*\)'.*/release: \1 \3 (versionCode \2)/p"
echo "release: signer certificate SHA-256 $got"
if command -v sha256sum >/dev/null; then sum=$(sha256sum "$out"); else sum=$(shasum -a 256 "$out"); fi
echo "release: android/$out SHA-256 ${sum%% *}"
