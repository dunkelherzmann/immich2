<!-- Study of Immich Android v3.4.2 for Immich². Start here: summary, finding map, open unknowns, how the evidence was gathered. -->
# Study of the official Immich Android app (v3.4.2)

This folder records how the official Immich Android app, v3.4.2, works. Immich² (an Android spin of the app) needs
it for two things. First, the spin must keep upload and backup exactly as the official app does them. Second, it
must add a way to list the server's photos that are not on the phone and download the chosen ones.

## Summary

- **What was studied.** The `app-arm64-v8a-release.apk` from the GitHub release v3.4.2 (package
  `app.alextran.immich`, versionCode 3042299). Its SHA-256 equals the digest GitHub publishes for it. The study
  also covers the source at tag commit b6b4b80, the base of this repository's `main`, and the app running on an
  Android 16 emulator against a v3.4.2 test server.
- **The shipped app is this source.** The manifest, the Kotlin string literals and the Rust library's exported
  symbols all match the source, so the pages below can cite source lines.
- **One UI only.** v3.4.2 has only the Drift-based UI (once called the "beta timeline"). The old Isar code is gone
  and no switch brings it back.
- **Backup never deletes anything on the phone.** Only Free up space, Delete from device, Move to locked folder and
  the opt-in "Sync remote deletions" setting remove local files.
- **Matching is local and needs a hash.** The app counts a photo as "on the server" when its SHA-1 equals a server
  asset's checksum. It hashes only photos in albums picked for backup, so it can't match a photo in any other folder.
- **Download exists but doesn't close the loop.** The app can already download server photos, one at a time or many
  at once, into `DCIM/Immich`. Nothing links the saved file back to its server photo. It merges only when
  `DCIM/Immich` is a backup album and the saved bytes equal the server's.
- **One upstream quirk.** The Backup "trigger delay" slider saves its value, but the background worker only gets it
  when the "only while charging" switch is toggled.

## Pages

| Page | What it covers |
|---|---|
| [feature-inventory.md](feature-inventory.md) | Every screen, route, action, setting and server-version gate, with source lines; a parity checklist for the spin |
| [backup-flow.md](backup-flow.md) | Android backup: triggers, album selection, the candidate query, dedupe, the upload request, after-upload steps, errors, endpoints, what deletes local files |
| [local-library-and-matching.md](local-library-and-matching.md) | How the app reads the phone's library, computes checksums and decides a photo is already on the server |
| [remote-only-assets.md](remote-only-assets.md) | What the app already does with server-only photos (viewing, downloading, sharing) and the gap the download feature must close |
| [app-name.md](app-name.md) | Every place the app shows the name "Immich", and the technical ids that must change to install beside the official app |

## Finding map

The investigation records each finding with its evidence. This table shows which page covers it.

| Finding | Settled answer (short) | Covered in |
|---|---|---|
| fnd_1 | The APK is `app.alextran.immich` 3.4.2 (3042299), minSdk 26, targetSdk 36, signed by Alex Tran; its hash equals GitHub's digest | This page; [feature-inventory.md](feature-inventory.md) header |
| fnd_2 | The shipped build matches the source (manifest, 204 of 209 Kotlin literals, Rust JNI symbols) | This page, "How the evidence was gathered" |
| fnd_3 | Drift UI only; four tabs; 60+ routes; 11 settings sections, also seen at runtime | [feature-inventory.md](feature-inventory.md) §0, §1, §4 |
| fnd_4 | The local library comes from MediaStore (each bucket is an album); delta sync on Android 11+, a full sync on every resume | [local-library-and-matching.md](local-library-and-matching.md) §1; [backup-flow.md](backup-flow.md) §3 |
| fnd_5 | The checksum is the SHA-1 of the original, and only assets in backup-selected albums get hashed | [local-library-and-matching.md](local-library-and-matching.md) §2; [backup-flow.md](backup-flow.md) §4 |
| fnd_6 | "Already on server" is a local checksum join; candidates are hashed, selected, not excluded, with no remote match | [local-library-and-matching.md](local-library-and-matching.md) §3; [backup-flow.md](backup-flow.md) §3–4 |
| fnd_7 | Backup triggers: start, resume, settings changes, a MediaStore observer, an hourly worker | [backup-flow.md](backup-flow.md) §1 |
| fnd_8 | Upload: `POST /assets` multipart through native OkHttp, 3 at a time in the foreground, then stacks and album sync | [backup-flow.md](backup-flow.md) §5–6, §9 |
| fnd_9 | Backup never deletes or changes local media; what does delete is listed | [backup-flow.md](backup-flow.md) §10 |
| fnd_10 | The trigger-delay slider value doesn't reach the native worker | [backup-flow.md](backup-flow.md) §1; [feature-inventory.md](feature-inventory.md) §4 |
| fnd_11 | Viewing and downloading server-only photos; the saved file isn't linked back | [remote-only-assets.md](remote-only-assets.md) |
| fnd_12 | Every place the name shows, and the ids that clash with the official app | [app-name.md](app-name.md) |
| fnd_13 | At runtime the APK reaches a v3.4.2 server; after dunkelherzmann's login the badges, download, merge and backup run behaved as the source says | This page, "Runtime" |

## Open unknowns

These are the questions the study left open; each needed a device test or a spec decision. Items 7 and 8 are
settled in `SPECIFICATION.md`.

1. **Settled at runtime:** the logged-in scenarios (badges, a download, the merge, a backup run). See "Runtime"
   below.
2. **Reboot and background limits** (Craft unknown, medium): does WorkManager 2.9.1 restore the MediaStore observer
   after a reboot without an app start, and does the 19-minute background budget hold without a foreground service?
   ([backup-flow.md](backup-flow.md) §1.7)
3. **Downloaded bytes** (Craft unknown, medium, partly settled): for a plain, unedited JPEG, `saveImageWithPath`
   kept the bytes unchanged and the copy merged (see "Runtime"). Still open: motion photos, videos, and photos edited
   on the server, where `edited=true` returns the edited file. ([remote-only-assets.md](remote-only-assets.md))
4. **Hidden local copies** (Craft unknown, medium): with "selected photos only" access, and for files whose path
   doesn't exist (SD card, cloud-backed), which local copies does the sync miss, so that they wrongly look missing?
   ([local-library-and-matching.md](local-library-and-matching.md) §4)
5. **Upload bytes against hash bytes** (inference): the upload reads the file path while the hash reads the
   original through its content URI. If the two ever differ (location redaction, for instance), the server checksum
   won't match the local one. ([backup-flow.md](backup-flow.md) §11)
6. **Cost of hashing the whole library** on the first run (time and battery), and whether to hash in the background
   worker. Needed for the download feature, which must hash every folder.
7. **Whose photos count**: should partners' photos and other owners' shared-album photos count as "server photos"
   in the missing list? Settled: only the user's own photos (spec §3.3).
8. **Edited or original**: which version does dunkelherzmann want saved on the phone for a photo edited on the server? Settled:
   the original (spec §3.5), the only version that can match the server checksum.

## How the evidence was gathered

- **Investigation.** It was kept in Craft Anything: brief, plan, findings fnd_1 to fnd_13 with evidence ids, the
  unknowns above, and a hand-over. It lives in the study worktree's untracked `.investigation/` folder, beside the
  APK, the decompiled output and the screenshots. None of that is committed (size, and the APK is upstream's binary).
- **Static analysis of the APK.** apktool for the manifest and resources, and jadx for the Kotlin. jadx obfuscates
  the `sync/` and `core/` classes, so they were compared by string literals. The symbols of the Rust
  `libnative_core_ffi.so` were checked against `native/crates/native_core_ffi`. The Dart AOT snapshot was checked
  only through chosen strings (`DCIM/Immich`, `/sync/stream`).
- **Source reading.** Four subagents read the source, one per subject: features, backup, library and matching, and
  name places. The key claims were re-checked by hand at the cited lines: hashing only backup albums, the merged
  asset query, the candidate query, Android uploads through the foreground service, the trigger-delay quirk,
  workers enabled on every start, `DCIM/Immich`, and `edited=true`.
- **Labels in the pages.** **[S]** read in source, **[A]** confirmed in the shipped APK, **[R]** seen at runtime,
  **[I]** inference.

## Runtime

The official APK was installed on an Android 16 arm64 emulator and pointed at a v3.4.2 test server. Before login it
showed the server-URL step, then the email and password form, and its pre-login Settings list matched the source
(fnd_3, fnd_13). dunkelherzmann logged in once himself (the agent never types a password) and chose "Allow all" for photo
access. Then these scenarios ran:

| Scenario | What happened [R] |
|---|---|
| Timeline badges | The test pictures, on the server only, each show the outline cloud badge. A picture on both shows the cloud with a tick |
| Downloading a server-only photo | Download is in the viewer's ⋮ menu. The photo was saved as `DCIM/Immich/<original name>` and a download indicator appeared. The tile kept its "server only" cloud badge: the copy did not merge, because `DCIM/Immich` was not a backup album |
| Whether the download merges | After picking the `Immich` folder as a backup album (backup still off), the backup page showed it as already backed up, with nothing uploaded, and the tile turned to "on both". So the saved bytes equal the server's original, at least for a plain, unedited JPEG |
| A backup run | A picture added only to the phone stayed out of the timeline until its folder was picked for backup. With backup on, it uploaded within about 2 s and turned to "on both" |
| Upstream quirk | After you go back from the viewer, the photo just viewed shows no badge until you open another photo. The tile's indicators stay hidden while it is still the "current asset" (`thumbnail_tile.widget.dart:67-68,116-131`) |

The test picture was then trashed (it stays in the server's trash until that empties), and the test files were
removed from the phone. The app was left as it started:
six pictures on the server only, backup off.
