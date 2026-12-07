# Release APK (design)

How an Immich² APK for a real phone is built and signed. Builds for tests stay debug builds
(`scripts/build-android.sh`, `com.herbertcisneros.immich2.debug`).

## What it is

- **One APK, arm64 only** (`flutter build apk --release --target-platform android-arm64`): current Android phones are
  arm64, and one ABI keeps the APK smaller.
- **Application ID `com.herbertcisneros.immich2`**, no suffix, so it installs beside the official app
  (`app.alextran.immich`) and beside a debug build of Immich² (`….debug`).
- **Version 3.4.2-immich2**, version code 3040299 (upstream's `pubspec.yaml`). The `-immich2` suffix is the release
  build type's `versionNameSuffix` in `mobile/android/app/build.gradle`; upstream's version check (`SemVer`) reads it as
  3.4.2, as it reads a debug build's 3.4.2-DEBUG. The version code stays upstream's: the application ID differs from
  the official app's, so the two never compete for updates.
- **Signed with Immich²'s own key** (RSA 4096, PKCS12, valid 10,000 days, subject `CN=Immich2`; certificate SHA-256
  `B6:BC:6A:7E:71:B4:3E:12:B3:F4:61:A6:1B:67:5B:44:26:D9:AB:05:B3:A2:55:73:2C:57:4B:3F:80:C1:45:56`).

## The key

- Kept outside the repo, in `~/.local/share/immich2-release/` (folder mode 700, files 600) on the Mac and on the
  Linux worker: `key.jks` and `key.env`, whose `IMMICH2_KEY_ALIAS`, `IMMICH2_STORE_PASSWORD` and
  `IMMICH2_KEY_PASSWORD` lines are read as data, not run as shell. `IMMICH2_KEY_DIR` points elsewhere.
- The two copies are each other's backup. **Losing the key means a later Immich² can't update the installed one:** the
  phone would have to uninstall it first, which drops its local settings and login (photos on the phone and the server
  stay).
- Never in git (`mobile/android/.gitignore` ignores `**/*.jks` and `key.properties`), argv or a log.

## How the build signs it

Upstream's `build.gradle` already signs a release with `mobile/android/key.jks` and the passwords in the environment
(`ALIAS`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`), and quietly falls back to the debug key when the file is
missing. `scripts/build-android.sh --release`:

1. stops if `key.jks` or a `key.env` line is missing;
2. exports the three values to Gradle's environment, links `mobile/android/key.jks` to the key for the build and
   removes the link afterwards, even when the build fails;
3. builds, then compares the APK's signer certificate (`apksigner verify --print-certs`) with the key's, so a build
   signed with the debug key fails;
4. copies the APK to `mobile/build/immich2-release.apk` and prints its package, version, certificate and SHA-256.

On the Linux worker: `scripts/linux.sh --get-apk scripts/build-android.sh --release` builds it there (about 6 minutes)
and brings the APK back to the same path on the Mac.

## Trying it on an emulator

Only an arm64 emulator runs it: the Mac's `immich2-test` AVD (`scripts/emulator.sh`). The Linux worker's is x86_64 and
its system image can't run arm64 code (the app stops at launch: `libflutter.so` is for AArch64). First check
(2026-12-07, on the Mac's emulator): it installed beside the official app, showed v3.4.2-immich2, logged in to the
test server, and Server → phone opened and scanned. Uninstall it from a test emulator afterwards:
`scripts/immich2-parity-test.sh` installs a release build signed with the debug key over it with `adb install -r`,
which Android refuses while one signed with this key is there.

## Installing

Installing it on Herbert's phone is his step: `adb install mobile/build/immich2-release.apk` with the phone plugged in
(USB debugging on), or copy the file to the phone and open it (Android asks once to allow installs from that app).
Check its SHA-256 against the one the build printed first.
