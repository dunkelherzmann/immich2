# Parity with the official app: upstream's screens (first 46)

`SPECIFICATION.md` §1 says Immich² keeps every screen of the official v3.4.2 app unchanged, apart from its name and
the two Server → phone entry rows (§3.1). This page records the check of the 46 screens toured so far; the study's screens not yet toured are listed at the end.

## How it is checked

`scripts/immich2-parity-test.sh` installs the official app (the v3.4.2 GitHub release's `app-arm64-v8a-release.apk`,
its SHA-256 checked against GitHub's digest) and Immich² (a release-mode build) on the test emulator. It then sends
both through the same tour (`scripts/immich2_parity.py`), logged in to the local test server with the test account:

- Login: the server step and the login form.
- The four tabs: Photos (timeline), Search, Albums and Library.
- The account dialog, the Backup page, the viewer with its details panel, its ⋮ menu and the editor.
- Search's People, Location, Camera and Date filters, its text-search menu and a result page (Recently added).
- An album with its ⋮ options.
- Library's Favorites, Archived, Shared links, Trash, People, Places (the map), On this device, Memories, Folders,
  Locked Folder and Partners.
- Settings and each of its 11 sections, Logs, Licenses and Free Up Space.

Each screen is taken in light and in dark (the system's setting; both apps follow it), from a cold start, so a missing
step can't derail the rest. The script then puts each pair side by side and boxes every region that differs in red
(`immich2_parity.py compare`: a 12-pixel cell differs when any pixel's grey level differs by more than 32 of 255,
so faint shading is not counted; the phone's status bar is left out). The pairs are in `design/parity/`, the official app
on the left.

```bash
scripts/linux.sh scripts/emulator.sh -- scripts/immich2-parity-test.sh
mc-exec linux --get '~/Projects/immich2/android/build/parity.tar' android/build/parity.tar
```

## Result (2026-12-07, Linux emulator, Android 36)

Both apps reached all 46 screens in both modes (the run exited 0, both `missing.txt` empty). 31 of the 46 screens
show no difference above the threshold in either mode, and
every difference in the other 15 is expected:

| Difference | Screens | Why |
|---|---|---|
| The ² after the wordmark | server step, login, the app bar of Photos, Albums and Library, the account dialog | The name (§2) |
| "Immich²" in place of "Immich" in a sentence | Advanced (custom proxy headers), Notifications | The name (§2), in upstream's sentence |
| A "Server → phone" row after Free Up Space, which moves the rows below it down | Settings, the account dialog | §3.1's two entry rows |
| "Immich² is based on Immich…" above "Powered by Flutter", which moves the list down | Licenses | §2's credit to upstream |
| App Version "3.4.2 build.3040299" against "build.3042299" | the account dialog | The official release is split per ABI and Flutter adds 2000 for arm64; Immich² here is one APK for the emulator's ABI. The version is the same |
| A different picture behind the title | an album, its ⋮ menu, a search result | Upstream picks the header picture at random (`RandomAssetBackgroundImage`), so these differ by chance from run to run |
| The logo's shading, a blinking cursor | the server step, the Locked Folder PIN | The logo animates, and the cursor blinks |
| The lines in the log | Logs | Each app's own log since its start |
| The end of the Server Storage bar, by a pixel | the account dialog | The test server's disk filled a little between the two tours |

None of the 46 toured screens differs in any other way, so none is a bug.

## Not toured yet

The study (`docs/study/feature-inventory.md` §1.1 and §2.8) names these screens, which the tour does not reach yet:

- Reachable with the test data, for the next tour: Videos and Recently taken (Search's quick links); the Map
  (Places' header) and the location picker (viewer → Edit location); Slideshow; Create album, the asset-selection
  timeline (album → Add photos), user selection (Add users) and the album's activity (chat icon); Shared link
  create/edit (album ⋮ → Create shared link); Trash's ⋮ menu; Backup's album selection, options and upload details;
  custom proxy headers (Advanced); Troubleshoot (Advanced → troubleshooting); Free Up Space's preview; profile
  picture crop (viewer ⋮); a log entry's detail; an On this device album (the emulator has four).
- Need test data the server lacks: a Person page (machine learning is left out of the test server, so it finds no
  faces), the Memory viewer (the server made no memories from the test media: Memories is empty
  in both apps), Partner detail (the test account has no partner), Download info (a download in progress).
- Other pieces: the share intent (`intents-widgets`), change password (an admin-created account that must change it).
