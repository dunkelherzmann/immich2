#!/usr/bin/env bash
# Generates everything upstream keeps out of git (android/mise.toml's codegen task, without mise):
# the Dart OpenAPI client, build_runner output (drift, freezed, router), drift schema tests, pigeon and translations.
set -euo pipefail
. "$(dirname "$0")/env.sh"
# The stamp, written last, says a run finished: check.sh and build-android.sh rerun codegen without it.
STAMP="$IMMICH2_ROOT/android/generated/.immich2-codegen-done"
rm -f "$STAMP"
cd "$IMMICH2_ROOT/open-api"
# openapi-generator-cli, pinned like the root mise.toml (2.42.0; it fetches the generator jar openapitools.json names).
gen() { npx --yes @openapitools/openapi-generator-cli@2.42.0 "$@"; }
TEMPLATE_DIR=$(mktemp -d); trap 'rm -rf "$TEMPLATE_DIR"' EXIT
gen author template -g dart -o "$TEMPLATE_DIR" >/dev/null
patch --no-backup-if-mismatch -u "$TEMPLATE_DIR/api.mustache" <./templates/mobile/api.mustache.patch
patch --no-backup-if-mismatch -u "$TEMPLATE_DIR/serialization/native/native_class.mustache" <./templates/mobile/serialization/native/native_class.mustache.patch
rm -rf ../android/generated/openapi
gen generate -g dart -i ./immich-openapi-specs.json -o ../android/generated/openapi -t "$TEMPLATE_DIR" --additional-properties=useOptional=true >/dev/null
# The client's patches are the ones upstream's bin/generate-dart-sdk.sh applies, read from it so a release that adds or
# drops one needs no edit here.
patches=$(sed -n 's#^patch --no-backup-if-mismatch -u \.\./android/generated/openapi/\([^ ]*\) <\./patch/\([^ ]*\)$#\1 \2#p' bin/generate-dart-sdk.sh)
[ -n "$patches" ] || { echo "codegen: no client patches found in open-api/bin/generate-dart-sdk.sh" >&2; exit 1; }
while read -r target patchfile; do
  patch --no-backup-if-mismatch -u "../android/generated/openapi/$target" <"./patch/$patchfile"
done <<<"$patches"
rm ../android/generated/openapi/analysis_options.yaml
cd "$IMMICH2_ROOT/android"
flutter pub get
node ./scripts/build_runner_patch.mjs
dart run drift_dev make-migrations
dart run build_runner build --delete-conflicting-outputs
dart format lib/routing/router.gr.dart >/dev/null
dart run drift_dev schema generate --data-classes --companions drift_schemas/main/ test/drift/main/generated/
ls pigeon/*.dart | xargs -n1 -P4 -I{} dart run pigeon --input {}
dart format lib/platform/ >/dev/null
# Translations: every language of ../i18n with the app's self-references renamed to Immich² (scripts/immich2_name.py).
python3 ../scripts/immich2_name.py i18n build/i18n-immich2
dart run easy_localization:generate -S build/i18n-immich2
dart format lib/generated/codegen_loader.g.dart >/dev/null
dart run bin/generate_keys.dart
dart format lib/generated/translations.g.dart >/dev/null
touch "$STAMP"
echo "codegen: done"
