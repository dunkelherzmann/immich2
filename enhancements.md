# Enhancements

Herbert's requests for Immich², in his words, oldest first. Ticked in the change that ships them.

- [ ] 2026-12-06 (Android): **Immich², an Android spin of the Immich app.** Everything the official v3.4.2 Immich app does, with the phone-to-server upload and backup working exactly as before.
- [x] 2026-12-06 (Android): **Two-way gallery sync: server → phone.** On request, list the server's photos and videos that are not on the phone and offer to download the chosen ones.
- [x] 2026-12-06 (Android): **The app calls itself Immich².** "keep immich2 for folder consistency but make sure the app refers to itself as Immich²".
- [x] 2026-12-06 (Android): **Keep upstream's UI and wording; no ☰.** "No☰, immich2 should be an immich clone + server to phone sync, keep original ui and original wording".
- [x] 2026-12-06 (Android): **Recreate the server's albums on the phone.** "immich2 should recreate the albums on the server in the phone"; "using DCIM/Immich2 for photos and videos with no album is fine".
- [x] 2026-12-07 (scripts): **Emulator runs on Linux leave the `linux` build slot free.** Setup evaluation rec 3: an emulator run held `linux` 20+ minutes with three other projects' checks waiting. `scripts/linux.sh` now takes `emulator-linux` and `immich2-linux` (the worker's one checkout) for emulator runs, and `immich2-linux` and `linux` for the rest, like HDM's emulator runs.
- [x] 2026-12-07 (scripts): **Linux emulator runs hold `linux` only while they build.** The Overlord's request: `scripts/linux.sh` sends the checkout and runs the script's build phase (`IMMICH2_PHASE=build`) under `linux`, lets it go, then runs the emulator and the tests under `emulator-linux` alone; `emulator-stop-test.sh` now takes `emulator-linux` too.
- [x] 2026-12-07 (docs): **Immich²'s own README.** "ours is not immich but a clone made to solve the issue of being unable to sync from immich server to phone"; "explain how our clone app is the same and what differs from the original and why it was created", with a link and credit to Immich.
- [x] 2026-12-07 (Android): **A release APK signed with Immich²'s own key.** Only a debug APK existed. `scripts/build-android.sh --release` makes an arm64 release APK, `com.herbertcisneros.immich2` version 3.4.2-immich2, signed with a key kept outside the repo (`docs/design/release.md`). #4
