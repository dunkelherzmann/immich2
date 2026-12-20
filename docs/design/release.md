# Release APK (design)

How an Immich² APK for a real phone is built and signed. Builds for tests stay debug builds
(`scripts/build-android.sh`, `com.dnklhrzmnn.immich2.debug`).

## What it is

- **One APK, arm64 only** (`flutter build apk --release --target-platform android-arm64`): current Android phones are
  arm64, and one ABI keeps the APK smaller.
- **Application ID `com.dnklhrzmnn.immich2`**, no suffix, so it installs beside the official app
  (`app.alextran.immich`) and beside a debug build of Immich² (`….debug`).
- **Version 4.0.0-immich2**, version code 4000099 (upstream's `pubspec.yaml`). The `-immich2` suffix is the release
  build type's `versionNameSuffix` in `android/android/app/build.gradle`; upstream's version check (`SemVer`) reads it as
  4.0.0, as it reads a debug build's 4.0.0-DEBUG. The version code stays upstream's: the application ID differs from
  the official app's, so the two never compete for updates.
- **Signed with Immich²'s own key** (RSA 4096, PKCS12, valid 10,000 days, subject `CN=Immich2`; certificate SHA-256
  `B6:BC:6A:7E:71:B4:3E:12:B3:F4:61:A6:1B:67:5B:44:26:D9:AB:05:B3:A2:55:73:2C:57:4B:3F:80:C1:45:56`).

## The release number and updates

The app updates itself from the newest GitHub release (`SPECIFICATION.md`, "Updating itself"), comparing the tag
with its own version. A release published as `v3.4.3-immich2.N` is built with its number,
`scripts/build-android.sh --release --release-number N`, so the APK reports `3.4.3-immich2.N` (build.gradle reads
`IMMICH2_RELEASE_NUMBER`); the first release of an upstream version, `v3.4.3-immich2`, has none. An APK whose number
is lower than its tag's would offer its own release again. Each release has exactly one `.apk` asset, signed with
the key below: the app installs nothing else.

## The key

- Kept outside the repo, in `~/.local/share/immich2-release/` (folder mode 700, files 600) on the Mac and on the
  Linux worker: `key.jks` and `key.env`, whose `IMMICH2_KEY_ALIAS`, `IMMICH2_STORE_PASSWORD` and
  `IMMICH2_KEY_PASSWORD` lines are read as data, not run as shell. `IMMICH2_KEY_DIR` points elsewhere.
- The two copies are each other's backup. **Losing the key means a later Immich² can't update the installed one:** the
  phone would have to uninstall it first, which drops its local settings and login (photos on the phone and the server
  stay).
- Never in git (`android/android/.gitignore` ignores `**/*.jks` and `key.properties`), argv or a log.

## How the build signs it

Upstream's `build.gradle` already signs a release with `android/android/key.jks` and the passwords in the environment
(`ALIAS`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`), and quietly falls back to the debug key when the file is
missing. `scripts/build-android.sh --release`:

1. stops if `key.jks` or a `key.env` line is missing;
2. exports the three values to Gradle's environment, links `android/android/key.jks` to the key for the build and
   removes the link afterwards, even when the build fails;
3. builds, then compares the APK's signer certificate (`apksigner verify --print-certs`) with the key's, so a build
   signed with the debug key fails;
4. refuses an APK that asks anything but GitHub's API for updates, or that holds the builder's home folder in any
   file (`scripts/immich2_release_check.py`). The Rust library's build hook remaps the home folder to `~`
   (`--remap-path-prefix`). The compiled Dart names its plugin registrant by its `file://` path, so a release is
   built from a checkout of HEAD outside the home folder (`/Users/Shared/immich2-release` on the Mac,
   `/var/tmp/immich2-release` on Linux, `IMMICH2_RELEASE_TREE` to choose another; kept between builds) and the APK
   copied back; a checkout with uncommitted changes is refused;
5. copies the APK to `android/build/immich2-release.apk` and prints its package, version, certificate and SHA-256.

A test build for `scripts/immich2-update-test.sh` (`IMMICH2_UPDATE_URL` set) asks a local mock instead. It goes to
`android/build/immich2-update-test.apk`, never to the release path, and the test moves it into its own folder. Before
an APK is uploaded to a GitHub release, run `python3 scripts/immich2_release_check.py APK` on it again: it exits 1 for
a test build.

On the Linux worker: `scripts/linux.sh --get-apk scripts/build-android.sh --release` builds it there (about 6 minutes)
and brings the APK back to the same path on the Mac.

## Trying it on an emulator

Try it on the Mac's arm64 `immich2-test` AVD (`scripts/emulator.sh`). On the Linux worker's x86_64 one it stopped at
launch (`libflutter.so` is for AArch64), though that emulator runs the official arm64 APK; the cause wasn't looked
into, since phones are arm64. First check (2026-12-07, on the Mac's emulator): it installed beside the official app,
showed v3.4.2-immich2, logged in to the test server, and Server → phone opened and scanned. The parity test
uninstalls each app before installing it (`install_fresh` in `scripts/immich2_adb.sh`), so a copy signed with this key
doesn't block its debug-signed build.

## Installing

To install on your phone, copy the APK to it and open the file. Android may ask for permission to install
apps from that source. With USB debugging enabled, you can also connect the phone and run
`adb install android/build/immich2-release.apk`.
Check its SHA-256 against the one the build printed first.
