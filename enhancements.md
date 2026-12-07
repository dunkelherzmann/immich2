# Enhancements

Herbert's requests for Immich², in his words, oldest first. Ticked in the change that ships them.

- [ ] 2026-12-06 (Android): **Immich², an Android spin of the Immich app.** Everything the official v3.4.2 Immich app does, with the phone-to-server upload and backup working exactly as before.
- [x] 2026-12-06 (Android): **Two-way gallery sync: server → phone.** On request, list the server's photos and videos that are not on the phone and offer to download the chosen ones.
- [x] 2026-12-06 (Android): **The app calls itself Immich².** "keep immich2 for folder consistency but make sure the app refers to itself as Immich²".
- [x] 2026-12-06 (Android): **Keep upstream's UI and wording; no ☰.** "No☰, immich2 should be an immich clone + server to phone sync, keep original ui and original wording".
- [x] 2026-12-06 (Android): **Recreate the server's albums on the phone.** "immich2 should recreate the albums on the server in the phone"; "using DCIM/Immich2 for photos and videos with no album is fine".
- [x] 2026-12-07 (scripts): **Emulator runs on Linux leave the `linux` build slot free.** Setup evaluation rec 3: an emulator run held `linux` 20+ minutes with three other projects' checks waiting. `scripts/linux.sh` now takes `emulator-linux` and `immich2-linux` (the worker's one checkout) for emulator runs, and `immich2-linux` and `linux` for the rest, like HDM's emulator runs.
