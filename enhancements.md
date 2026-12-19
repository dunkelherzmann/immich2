# Enhancements

Changes in chronological order. I check them off as they ship.

- [ ] 2026-12-06 (Android): **Immich², an Android spin of the Immich app.** Everything the official v3.4.2 Immich app does, with the phone-to-server upload and backup working exactly as before.
- [x] 2026-12-06 (Android): **Two-way gallery sync: server → phone.** On request, list the server's photos and videos that are not on the phone and offer to download the chosen ones.
- [x] 2026-12-06 (Android): **The app calls itself Immich².** "keep immich2 for folder consistency but make sure the app refers to itself as Immich²".
- [x] 2026-12-06 (Android): **Keep upstream's UI and wording; no ☰.** "No☰, immich2 should be an immich clone + server to phone sync, keep original ui and original wording".
- [x] 2026-12-06 (Android): **Recreate the server's albums on the phone.** "immich2 should recreate the albums on the server in the phone"; "using DCIM/Immich2 for photos and videos with no album is fine".
- [x] 2026-12-07 (scripts): **Emulator runs on Linux leave the `linux` build slot free.** Setup evaluation rec 3: an emulator run held `linux` 20+ minutes with three other projects' checks waiting. `scripts/linux.sh` now takes `emulator-linux` and `immich2-linux` (the worker's one checkout) for emulator runs, and `immich2-linux` and `linux` for the rest, like HDM's emulator runs.
- [x] 2026-12-07 (scripts): **Linux emulator runs hold `linux` only while they build.** The Overlord's request: `scripts/linux.sh` sends the checkout and runs the script's build phase (`IMMICH2_PHASE=build`) under `linux`, lets it go, then runs the emulator and the tests under `emulator-linux` alone; `emulator-stop-test.sh` now takes `emulator-linux` too.
- [x] 2026-12-07 (docs): **Immich²'s own README.** "ours is not immich but a clone made to solve the issue of being unable to sync from immich server to phone"; "explain how our clone app is the same and what differs from the original and why it was created", with a link and credit to Immich.
- [x] 2026-12-07 (Android): **A release APK signed with Immich²'s own key.** Only a debug APK existed. `scripts/build-android.sh --release` makes an arm64 release APK, version 3.4.2-immich2, signed with a key kept outside the repo (`docs/design/release.md`). #4
- [x] 2026-12-16 (Android) **Mirror Backup from server to phone.** Place a server with a down arrow beside Backup. Choose server albums, show totals and remaining files, and automatically save missing originals under DCIM when switched on. Skip content already at its destination in either direction.
- [x] 2026-12-16 (Android) **Verify two-way sync and finish the Pixel installation.** Exercise real transfers, retries after interruption, name conflicts and integrity on isolated test media. Keep personal files intact. Land locally. Publication, profile updates and signed release materials follow separate authorization.
- [x] 2026-12-16 (Android) **Save originals under DCIM.** Put album folders directly in DCIM and files without an album in DCIM itself. Leave existing copies in place.
- [x] 2026-12-16 (Android) **Bring Immich Utilities to the phone.** Include Review duplicates, Review large files, and Manage location from the upstream Utilities page.
- [x] 2026-12-16 (Android) **Run the library utilities inside Immich².** Use the signed-in session without opening a browser or requiring a second login.
- [x] 2026-12-16 (Android) **Limit Utilities to three tools.** Leave out Workflows and the Download section.
- [x] 2026-12-16 (Android) **Rename Server → phone to Restore from Server.** Use the same name throughout the app and translate it in each supported language.
- [x] 2026-12-16 (Android) **Copy the signed Pixel APK to my NAS Downloads folder.** Verified the copy of `immich2-3.4.2-restore-964dce5d.apk` by SHA-256.
- [x] 2026-12-16 (Android) **Suggest the best duplicate and resolve groups in bulk.** Match Immich's automatic choice and offer Deduplicate All and Keep All.
- [x] 2026-12-16 (Android) **Put the down arrow inside the server icon.** The inset arrow is on the toolbar and restore switch. I replaced the two-drive reference with option 2 below.
- [x] 2026-12-16 (Android) **Remove the contour around the restore arrow.** Draw a new icon, show me the preview and wait for approval before using it.
- [x] 2026-12-16 (Android) **Match Backup sizing.** Match the server and its arrow to the visible size of the upload cloud and arrow.
- [x] 2026-12-16 (Android) **Redesign the entire restore icon.** Supersedes the original two-drive reference. Show new designs alongside Backup before applying one.
- [x] 2026-12-16 (Android) **Use option 2.** I chose the sloped drive with an inset arrow above a single status light.
- [x] 2026-12-16 **Push the landed Immich² changes to GitHub and update the profile README.** No release requested.

- [x] 2026-12-16 (Android) **Find exact and similar photos and videos.** Compare Krokiet and Immich in three lenses and flag potential copies across formats and sizes in Review duplicates.

- [x] 2026-12-16 **Push the photo and video scanner to GitHub and update the profile.**
- [x] 2026-12-16 **Include the latest signed APK in GitHub Releases with each requested Immich² push.** Rebuild when needed and provide checksums and installation guidance.
- [x] 2026-12-16 (docs) **Feature Restore from Server in the README.** Show the Photos toolbar, automatic album downloads and how to restore individual files.
- [x] 2026-12-16 (docs) **Verify the README download paths.** Show DCIM/ for files without an album and DCIM/Travel/ for an album.
- [x] 2026-12-16 (docs) **Check the storage path visible in the README pictures.** Replace the old mockups with Android captures showing Restore from Server and DCIM.
- [x] 2026-12-16 (Android) **Use com.dnklhrzmnn.immich2 as the app ID.** Update builds, tests, documentation and any pictures showing the ID.

- [x] 2026-12-16 (docs) **Show Restore from Server in the signed Android build.** Capture the album picker entry point, counts after selection and manual scan screen.

- [x] 2026-12-17 (docs) **Write the spec and project notes in my voice.** Describe the app directly and use `dunkelherzmann` for credit.

- [x] 2026-12-17 (Android) **Move Immich² onto upstream's new release.** Immich² now follows Immich v3.4.3, upstream's newest stable release (v4.0.0 is still a release candidate). The version reads 3.4.3-immich2.

- [x] 2026-12-17 (Android) **Update itself from GitHub.** "make immich2 capable of checking for updates on my github profile and to update itself using the latest newest release available on my github"

- [x] 2026-12-15 (all) **Normalize the repo to /core, /windows, /linux, /macos and /android.** The app is in `android/` and the Rust library in `core/` ("Use our own coding conventions"). Git follows the move when an upstream release is merged; `docs/upstream-merge.md` says how.
- [x] 2026-12-18 (Android) **Move Immich² onto upstream's Immich v4.** "Immich 4 is out." Immich² follows Immich v4.0.0, and the version reads 4.0.0-immich2. Tested against an Immich v3.4.2 server (the device test); a v4 server wasn't tried.
