# How the app reads the phone's library and decides what is on the server

Immich Android v3.4.2 (tag commit b6b4b80). Paths are relative to `mobile/`; `K/` stands for
`android/app/src/main/kotlin/app/alextran/immich/`. Each claim rests on the source line cited. Labels:
**[S]** read in source, **[A]** confirmed in the shipped APK, **[I]** inference. Evidence ids are in the
investigation (`.investigation/immich-android-v3.4.2.cany`, findings fnd_4 to fnd_6; map in README.md).

## 1. Reading the local library

**Native side (Kotlin, Pigeon `NativeSyncApi`)** [S][A]
- The contract is `pigeon/native_sync_api.dart:119-159`. It covers full/delta sync, checkpoints, albums, assets per
  album, hashing, the phone's trash and restore-from-trash.
- The implementation is chosen at `K/MainActivity.kt:52-57`: `NativeSyncApiImpl30` on Android 11+ (R-extension ≥ 1),
  else `NativeSyncApiImpl26`. Both extend `K/sync/MessagesImplBase.kt`.
- Every query goes to `MediaStore.Files.getContentUri(volume)` limited to images and videos
  (`MessagesImplBase.kt:65-70`). **An "album" is a MediaStore bucket (folder)** (`:71`, `:306-353`). A null bucket
  name becomes "Internal Storage" (`:344`).
- Columns read (`:72-99`): `_ID, DATA, DISPLAY_NAME, DATE_TAKEN, DATE_ADDED, DATE_MODIFIED, MEDIA_TYPE, BUCKET_ID,
  WIDTH, HEIGHT, DURATION, ORIENTATION`, `IS_FAVORITE` (Android 11+), and `_special_format`, or `MIME_TYPE` + `XMP`,
  to detect motion photos and animations.
- Rows with a blank name, bucket or path, **or whose file path does not exist on disk**, are reported as deleted
  (`:163-170`). The created date is DATE_TAKEN, else the earlier of modified and added (`:178-183`).
- Ordinary queries don't ask for trashed items, so MediaStore's default leaves them out [I]. The trash is read only by
  `getTrashedAssets` with `MATCH_ONLY` (`K/sync/MessagesImpl30.kt:103-127`).
- Delta sync on Android 11+: a checkpoint of `MediaStore.getVersion` plus a generation per volume, kept in
  SharedPreferences `Immich::MediaManager` (`MessagesImpl30.kt:20-56`). Rows with
  `GENERATION_MODIFIED/ADDED > stored` count as changes (`:62-101`). On Android 8 to 10 every sync is full
  (`MessagesImpl26.kt:11-31`).

**Dart side** (`lib/domain/services/local_sync.service.dart`) [S]
- `sync({full})` (`:45-126`) mirrors the phone's trash first, if "manage local media" is on and MANAGE_MEDIA is
  granted. It then does a full or delta sync. Android can't report album deletions in a delta, so it marks and sweeps
  every album's asset ids (`:80-92`). It ends with `checkpointSync`.
- A full sync compares device albums with DB albums. An album whose name, count and date haven't changed is skipped.
  Otherwise there is an "additions only" fast path, or a per-asset diff of dates, size and duration (`:128-341`).
- **Every app resume on Android forces a full sync** (`lib/providers/app_life_cycle.provider.dart:135-137`), and so
  do splash and login. The background worker and post-download refresh use the delta [S].

**Permissions** [S][A]: the manifest asks for `READ_MEDIA_IMAGES/VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED`,
`ACCESS_MEDIA_LOCATION`, `MANAGE_MEDIA` and legacy storage (≤ API 32). The app treats photos + videos granted as
"granted", anything less as "limited", and on API 29+ also needs media-location access
(`lib/domain/services/device_permission.service.dart:16-46`). Under "selected photos only", MediaStore returns only
the chosen items, and the sync doesn't handle that specially [I].

**Local tables (drift, schema 35, `lib/data/db/main/table/local/`)** [S]
- `local_asset_entity` (`asset.dart:14-42`) has: `id` (MediaStore _ID), name, type, dates, size, duration,
  **`checksum` (nullable)**, favourite, orientation, playback style, `previous_checksum`. It is indexed on checksum.
- `local_album_entity` (`album.dart:8-26`) has: bucket id, name, `updated_at`, **`backup_selection`** (0 selected,
  1 none, 2 excluded; new albums default to none) and `linked_remote_album_id`.
- `local_album_asset_entity` links assets and albums (an asset is in exactly one bucket on Android [I]).
  `trashed_local_asset_entity` holds the phone's trash.
- When an asset's `updated_at` changes, the upsert moves the old checksum to `previous_checksum` and clears
  `checksum` (`lib/infrastructure/repositories/local_album.repository.dart:329-365`).

## 2. Checksums

- **SHA-1 of the original file**, read in 2 MiB blocks through `MediaStore.setRequireOriginal` (so location EXIF is
  kept), Base64 without line breaks. It runs 16 at a time and can be cancelled (`K/sync/MessagesImplBase.kt:53-54`,
  `:447-504`) [S][A].
- The server stores the same SHA-1 and sends it Base64 in sync (`server/src/repositories/crypto.repository.ts:45-50`,
  `server/src/services/sync.service.ts:36`), so the two compare directly [S].
- Hashing (`lib/domain/services/hash.service.dart:40-81`) runs after sync on resume, at splash, in the background
  worker, after a download and from the Sync Status page. It works in batches of 512.
- **It hashes only assets in albums marked for backup** (`getBackupAlbums()`, `hash.service.dart:48`), plus trashed
  copies from those albums, and only those whose checksum is still empty [S]. **Assets in any other folder never get
  a checksum**, so the app can never tell whether the server already has them.
- The checksum is stored in `local_asset_entity.checksum`. There is no separate hash cache [S].

## 3. Deciding an asset is already on the server

- **Server state** arrives through `POST /sync/stream` as JSON lines
  (`lib/infrastructure/repositories/sync_api.repository.dart:37-116`). Events are applied in groups and acknowledged
  (`lib/domain/services/sync_stream.service.dart:158-190`).
- Your own assets, partners' assets and shared-album assets **all go into one table, `remote_asset_entity`**, told
  apart only by `owner_id` (`sync_stream.service.dart:207-280`). It is unique on (owner, checksum), or
  (owner, library, checksum) for external libraries (`lib/data/db/main/table/remote/asset.dart:9-63`). Server trash
  is `deleted_at`; `visibility` is timeline 0, hidden 1, archive 2, locked 3.
- **The match is by checksum only** (`lib/data/db/main/query/merged_asset.drift`):
  - A server asset shows on the main timeline if it isn't deleted, has visibility timeline, and its owner is you or a
    partner shown in your timeline. Its `local_id` is any local asset with the same checksum (`:7-45`).
  - A local asset shows only if **no server asset with its checksum belongs to those owners**, **and** it is in at
    least one album selected for backup and in no excluded album (`:70-88`).
  - So a partner's copy of a photo also counts as "on the server" for your local copy [S].
- **Three states** (`lib/domain/models/asset/base_asset.model.dart:14`): `local`, `remote`, `merged`. The thumbnail
  badge (`lib/presentation/widgets/images/thumbnail_tile.widget.dart:158-184`) shows cloud-off for phone only, cloud
  for server only, and cloud-done for both. The setting `timeline.storageIndicator` (default on) controls it.
- Some views never look at the phone: partner page, favourites, recently added, locked folder and videos
  (`lib/infrastructure/repositories/timeline.repository.dart:303-361`, `:629-642`). They show every item as
  server-only even when the phone has it [S].
- The legacy Isar-based timeline is gone in this version. Only names remain (no Isar in `pubspec.yaml`) [S].

## 4. What this means for "download what's missing" (input for the spec, not decided here)

1. "Missing on this phone" = server assets owned by the user, not deleted, visibility timeline (and archive?), with no
   `local_asset_entity` row of the same checksum.
2. That is only true once **every** local folder is hashed, not only backup folders. Until then, the list would
   wrongly include photos that are on the phone in a non-backup folder.
3. Under "selected photos only" access the phone looks emptier than it is, so the list would over-report [I].
4. Files skipped because their path doesn't exist (`MessagesImplBase.kt:166`) could hide real copies on removable or
   cloud-backed volumes [I]. This needs a device test.
