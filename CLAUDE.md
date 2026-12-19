# Immich² (immich2): notes for agents

Immich² is my Android fork of the Immich mobile app (upstream v4.0.0, AGPL-3.0). It does everything the
official app does. Server → phone mirrors Backup for selected server albums and keeps the manual scan.
See `SPECIFICATION.md`. Only run reset and uninstall tests behind `require_test_emulator` on immich2-test.
How the new feature fits upstream's code: `docs/design/two-way-sync.md`. The study of the official app (W1's lane):
`docs/study/`.

## Interface and wording

Keep Immich's screens and wording. Use the Immich² name and put Restore from Server next to Backup.
Reuse Immich's widgets and strings. Add a string only if Immich has no label for the action.
Don't add a separate menu.

Write project text in my voice. Describe the app directly. Use `dunkelherzmann` when attribution is needed.

## The repo

- When updating the README, open the screenshots on GitHub and local main. Check the paths and labels
  visible in each image against the Android app. Early mockups show an obsolete download folder.

- Land through `land.sh` on the local origin in ~/Git after checks and review. Push and publish to GitHub
  without asking once checks and review pass (my standing release rule). Keep upstream fetch-only.
- Each Immich² GitHub push includes the latest signed Android APK as a full GitHub Release unless I ask for source only. Use the verified build for the current source or rebuild if it is stale. Keep older releases and avoid duplicating an existing release. Verify the signer, tag, uploaded APK and SHA256SUMS.txt. Include installation steps and caveats following Remixer, then refresh the profile README.
- In Codex, ask a fresh Reviewer to include the full reviewed commit SHA in the top-level `head` field of its first JSON verdict. `land.sh` reads that field through `review-check.py`.
- **Licence:** AGPL-3.0, like upstream. Keep upstream's copyright, `LICENSE` and the credit on the licences page
  (`android/lib/constants/immich2.dart`, `kAppLegalese`).
- **Layout:** the Flutter app (upstream's `mobile/`) is in `android/`, its Gradle project in `android/android/`; the
  shared Rust library (upstream's `native/`) is in `core/`. Merge a later upstream release as `docs/upstream-merge.md`
  says: git follows the two moves, so upstream's changes land in `android/` and `core/`.
- **Android only.** The iOS project (`android/ios/`), `web/`, `server/`, `machine-learning/` and `docs/` (Docusaurus)
  are upstream's, kept unchanged for reference and easy merges of later upstream tags.
- **Keep the diff against upstream small:** new code in new files (`immich2` in their names) where possible; edits to
  upstream files only where a hook is needed, each one listed in `docs/design/two-way-sync.md`.
  Some upstream files have CRLF line endings (`android/lib/main.dart`): an edit that saves them as LF turns the whole
  file into diff; keep their endings (`git diff --stat main` shows it).

## The name

The app calls itself **Immich²** (small squared 2, U+00B2) wherever it shows its own name: launcher label
(`resValue app_name` in `android/android/app/build.gradle`), window title (`kAppName`), the "²" after upstream's
wordmark images (`Immich2Mark`), licences page, notifications, share subjects, widgets and every translation. Folder,
package, file and script names use `immich2`. **"Immich" alone means the server or the upstream project** ("Immich
server", "Buy Immich", "My Immich", the `immich://` scheme) and stays.

- Translations: upstream's `i18n/*.json` stay untouched. `scripts/immich2_name.py i18n` writes a renamed copy to
  `android/build/i18n-immich2/` at codegen time, renaming only the keys in `APP_KEYS` (the app on the phone), with the
  name's spellings in other scripts in `TRANSLITERATIONS`. A key the app uses that names Immich must be in `APP_KEYS`
  or `SERVER_KEYS`, or the check fails. Immich²'s own strings are English `immich2_` keys in `i18n/en.json`; their
  translations, in upstream's own terms for each language, are in `android/i18n-immich2/<language>.json` and are merged
  into the copy. Every language upstream translates (a non-empty `i18n/<language>.json`) needs every `immich2_` key,
  with the English text's placeholders and paths, or the check fails: a new key is translated in the same change.
- `scripts/immich2_name.py check` (part of `scripts/check.sh`) fails when any user-facing string in the Dart, Kotlin or
  Android resources, or any `APP_KEYS` translation in any language, still names the app "Immich" alone.
- Application ID `com.dnklhrzmnn.immich2` (debug builds add upstream's `.debug` suffix), so it installs beside
  the official app (`app.alextran.immich`). The Kotlin namespace stays `app.alextran.immich` (upstream's sources).

## Build and test

```bash
scripts/build-android.sh            # codegen when missing, name check, debug APK (under the "mac" slot)
scripts/build-android.sh --codegen  # regenerate everything first (after i18n, drift, pigeon or route changes)
scripts/build-android.sh --release  # arm64 release APK signed with Immich²'s key: android/build/immich2-release.apk
scripts/check.sh                    # name check, Flutter unit tests, debug APK (under the "mac" slot)
scripts/check.sh --quick            # name check only
scripts/linux.sh scripts/check.sh   # the same on the Linux worker (any script; --get-apk brings the APK back)
scripts/immich2-device-test.sh                    # Server → phone on the Mac's emulator
scripts/linux.sh scripts/immich2-device-test.sh   # the same on the Linux worker's emulator and test server
scripts/emulator-stop-test.sh                     # a killed emulator run keeps the phone's last writes
scripts/emulator.sh -- scripts/immich2-reinstall-test.sh APK  # install_fresh replaces a copy signed with another key
scripts/immich2-update-test.sh build && scripts/emulator.sh -- scripts/immich2-update-test.sh run  # self-update, mock GitHub
```

- **Builds and tests go to the Linux worker** (`scripts/linux.sh`, under the Mac's `linux` slot): it ships this
  checkout as it is (HEAD as a git bundle, uncommitted changes, new files) to `~/Projects/immich2` there (upstream's
  v3.4.2 tag plus our commits) through Master Control and runs the script there. Emulator runs work there too
  (`emulator.sh`, `immich2-device-test.sh`, `emulator-stop-test.sh`) in two phases: linux.sh sends the checkout and
  the script builds (`IMMICH2_PHASE=build`) under `linux`, then lets it go and runs the emulator and the tests under the
  Mac's `emulator-linux` slot alone, shared with HDM. A script that builds says so with a `# IMMICH2_PHASE: build` line.
- **The release key** lives outside the repo in `~/.local/share/immich2-release/` (`key.jks`, `key.env`) on the Mac and
  on Linux, each the other's backup: never copy it into the repo, argv or a log; losing both means a later release
  can't update the installed app (`docs/design/release.md`).
- **Stop the emulator only through `emulator.sh`** (end its command, or stop its task): it flushes the phone's disk
  first. Killing the emulator process loses the phone's last seconds of writes, an Immich sync step the server already
  counts as received among them, and that step is never sent again.

- Toolchain (`scripts/env.sh`): Flutter pinned by `android/mise.toml` (3.47.9) in `~/.local/share/flutter/<version>`, installed by `env.sh` when missing;
  JDK 21 from Homebrew (`openjdk@21`) on the Mac, `/usr/lib/jvm/java-21-openjdk-amd64` on Linux; the Android SDK in
  `~/Library/Android/sdk` on the Mac, `~/Android/Sdk` on Linux (both shared with Herb's Download Manager: never change
  their packages or AVDs); Rust from rustup (channel pinned by
  `core/crates/native_core_ffi/rust-toolchain.toml`, built by the `native_core` build hook). No mise needed.
- Generated code (OpenAPI client in `android/generated/`, drift, freezed, router, pigeon, translations in
  `android/lib/generated/`) is not in git; `scripts/codegen.sh` makes it.
  As its last step it writes a hash of its inputs to `android/generated/.immich2-codegen-done`; the scripts run
  `codegen.sh --if-stale`, which regenerates when that stamp is missing or the hash differs, so a run stopped midway
  or generated code from older sources (a checkout kept across an upstream merge) is redone by the next check or build.
- **Slots:** heavy runs take the Mac's `mac` slot, Linux runs the `linux` slot, the Mac's emulator the `emulator` slot and
  Linux's emulator `emulator-linux` (after its build phase under `linux`); every Linux run first takes `immich2-linux`
  for the whole run, since each one replaces the one checkout there. All through
  `~/.agents/library/owner-preferences/scripts/slot.py run RESOURCE -- COMMAND` (the scripts do it). **Never run
  `./gradlew --stop`** or kill another project's Gradle daemon or emulator: HDM's workers share both.
- Emulator: AVD `immich2-test` (Android 36, Google APIs, Pixel 8), headless: arm64 on the Mac, x86_64 with KVM and
  `-gpu swiftshader_indirect` on Linux (needs no display; emulator 37.3.10's default renderer there crashes on
  Flutter's drawing), beside HDM's `hdm-test` and `crew-test`, which it never touches.
- **Test data only:** a local test server with test accounts and free test media. Never my personal Immich server,
  account or library.
- Test servers (test accounts and test media only):
  - **Immich² test server**: Immich v3.4.2 in Colima (`colima start`, then `docker-compose up -d` in
    `~/.local/share/immich2-test-server/`, outside the repo; machine learning left out). It listens on
    **127.0.0.1:2284** (the emulator reaches it at `http://10.0.2.2:2284`). Test account: email
    `test@immich2.test`, password in `~/.local/share/immich2-test-server/test-account.env` (never copied into the repo
    or a message); test pictures in `media/` there.
  - **Immich² test server on Linux**: the same account, media and albums on **Immich v4.0.0** (the Mac's stays on
    v3.4.2, so both versions are tested), made and started by `scripts/immich2-test-server.sh up` (podman pod
    `immich2-test`, also on **127.0.0.1:2284**, so the same `10.0.2.2:2284`; data in
    `~/.local/share/immich2-test-server/v4` there; `test-account.env` and `media/` in the folder above were copied once
    from the Mac's). `immich2-device-test.sh` starts it and stops it again.
  - **Gallery Syncher's Linux test server** (its pod `immich-test`, `IMMICH_TEST_URL` in `~/Projects/gallery-syncher/scripts/hosts.env`):
    Use the address in that local file, reached from the Mac or the emulator only through a relay on 127.0.0.1:2283 when a session
    runs one. Its accounts are Gallery Syncher's: don't create or change accounts there.

## Lanes (while the pool works on it)

- W1 (study) writes only `docs/study/`; W2 (source and server) owns the rest of this phase: `scripts/`,
  `docs/design/`, `SPECIFICATION.md`, `enhancements.md`, `bugs.md`, this file. Each feature is built in a worktree
  of its own, once I approve its spec and its mockup in `design/`.
- Trackers: each request at the end of `enhancements.md`, every bug at the end of `bugs.md`, never
  reordered, ticked in the change that ships it.
