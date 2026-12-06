# Two-way sync: server → phone (design)

How Immich²'s "Server → phone" check fits into upstream's v3.4.2 code. The user-facing behaviour is in
`SPECIFICATION.md` §3; this file says where the code goes and why. File references are to v3.4.2 (b6b4b80); `mobile/`
paths are under `mobile/lib/` unless they start with `android/`.

## 1. What upstream already has

### Server and API

| Need | Endpoint or entity | Where |
|---|---|---|
| The user's assets with checksums, incrementally | `POST /sync/stream` (JSON lines) with `AssetsV2`, `PartnerAssetsV2`, `AlbumsV2`, `AlbumToAssetsV1`…, acknowledged with `POST /sync/ack` | `server/src/controllers/sync.controller.ts:20-72`; types `server/src/enum.ts:1056,1100`. `AssetsV1` is refused with a 400 in this server (`sync.service.ts:329-331`) |
| Asset fields | `SyncAssetV2`: id, ownerId, originalFileName, checksum, fileCreatedAt, localDateTime, type, deletedAt, isFavorite, visibility, livePhotoVideoId, stackId, libraryId, isEdited, width, height, duration… | `server/src/dtos/sync.dto.ts:90-112` |
| Checksum format | base64 of the SHA-1 of the file's bytes (`mapSyncAssetV2`) | `server/src/services/sync.service.ts:34-38`, `server/src/utils/bytes.ts:27-33` |
| Not a content hash | External-library assets use `sha1-path` (a hash of the path), recognised by `libraryId != null` | `server/src/enum.ts:54-59` |
| Download the original | `GET /assets/{id}/original?edited=false` (`edited=true` returns the edited full-size file, whose bytes differ from the checksum) | `server/src/controllers/asset-media.controller.ts:92-109`, `asset-media.service.ts:244-260` |
| Several at once (zip) | `POST /download/info` + `POST /download/archive` (adds live-photo motion parts) | `server/src/controllers/download.controller.ts:16-47`, `download.service.ts:58-76` |
| Server-side duplicate check | `POST /assets/bulk-upload-check` (`[{id, checksum}]` → accept/reject), by the caller's own assets only | `asset-media.controller.ts:180-196`, `asset.repository.ts:672-679` |
| Albums | `AlbumV2` and `AlbumToAssetV1` in the sync stream; `GET /albums` | `sync.dto.ts:240-258`, `album.controller.ts:29` |

No new server endpoint is needed: **Immich² works with an unmodified Immich server.**

### Mobile app

- **Remote assets** are already mirrored into the drift database by the sync stream:
  `RemoteAssetEntity` (`data/db/main/table/remote/asset.dart:30-63`: id, checksum, ownerId, deletedAt, visibility
  `timeline|hidden|archive|locked`, libraryId, livePhotoVideoId, isEdited…), written by
  `infrastructure/repositories/sync_stream.repository.dart:282-325`. Remote albums: `RemoteAlbumEntity`,
  `RemoteAlbumAssetEntity`.
- **Local assets**: `LocalAssetEntity` (`data/db/main/table/local/asset.dart:14-42`, MediaStore id, nullable
  `checksum`, indexed), device albums `LocalAlbumEntity` with `backupSelection selected|none|excluded`.
- **Hashing**: native SHA-1 → base64 (`android/.../sync/MessagesImplBase.kt:407-460`), the same format as the server.
  Driven by `domain/services/hash.service.dart:40-146`. **Only assets in albums selected for backup are hashed**
  (`local_album.repository.dart:60-65`, `:247-256`); everything else keeps `checksum = NULL`.
- **Merged timeline**: `data/db/main/query/merged_asset.drift:10` finds a remote asset's local copy by
  `lae.checksum = rae.checksum`.
- **Backup candidates**: `infrastructure/repositories/backup.repository.dart:82-114`: a local asset in a selected
  album, not in an excluded one, hashed, and with **no remote asset of the same checksum owned by the user**.
- **Existing single download** ("Download" in the viewer and the bottom sheets, `presentation/actions/download.action.dart`):
  `repositories/download.repository.dart:70-132` (background_downloader), then `services/download.service.dart:79-116`
  saves through photo_manager into MediaStore at `DCIM/Immich`. It asks for `edited=true`
  (`utils/image_url_builder.dart:5-7`) and passes no creation date, so the gallery dates the copy "now".

## 2. Where the new code goes

New code lives in new files under `mobile/lib/immich2/server_to_phone/`, so upstream rebases stay easy:

| Part | File | Does |
|---|---|---|
| Model | `immich2/server_to_phone/missing_asset.model.dart` | A remote asset missing on the phone: id, checksum, name, type, size, taken date, album names, live-photo id |
| Query | `immich2/server_to_phone/missing_assets.repository.dart` | §3's query over the drift tables (no network), written with drift's Dart query builder rather than a `.drift` file: upstream's `build.yaml` generates drift code only under `data/db/` and `infrastructure/repositories/`, so a `.drift` file here would need an upstream edit |
| Hashing | `immich2/server_to_phone/hash_all.service.dart` | Hashes the local assets that have no checksum yet, in every device album (§3) |
| Download | `immich2/server_to_phone/download.service.dart` | Queue on upstream's download transport, saving into MediaStore, verification (§4, §5) |
| Settings | `immich2/server_to_phone/settings.dart` | Include archived: stored like upstream's `SettingsKey` entries (`domain/models/settings_key.dart`, `domain/models/config/app_config.dart`) under `immich2*` keys |
| Page | `immich2/server_to_phone/server_to_phone_settings.dart` | A Settings section page built like upstream's `widgets/settings/free_up_space_settings.dart`, from upstream widgets and strings (`SPECIFICATION.md` §3, Herbert's rule); mockup in `design/` |
| Preview | `immich2/server_to_phone/server_to_phone_preview.page.dart` (`@RoutePage()`) | The list, like upstream's `CleanupPreview` but on upstream's `Timeline` with a fading sliver app bar; selection and the Download action from upstream's multiselect and bottom sheet; progress through upstream's download page and notification |

### The engine's interface (what the page builds on)

Stable; a change to it is announced to whoever builds on it. All under `package:immich_mobile/immich2/server_to_phone/`.

```dart
// missing_asset.model.dart
class MissingAssetAlbum { final String id; final String name; }
class MissingAsset {
  final String id, checksum, name;   // name: the server's original file name (shown only, never compared)
  final AssetType type;              // image | video
  final DateTime createdAt;          // taken date (the server's fileCreatedAt); the list is newest first
  final DateTime? localDateTime;     // taken date in the photo's own time zone
  final int? fileSize;               // bytes, from the server's EXIF; null when unknown (sum for "2.3 GB")
  final int? durationMs;
  final bool isEdited;               // edited on the server: the original is what gets downloaded
  final String? livePhotoVideoId;    // motion part of a live photo, downloaded with the still
  final String? stackId;
  final List<MissingAssetAlbum> albums;     // its server albums, oldest first (createdAt, then id)
  MissingAssetAlbum? get firstAlbum;        // where it is saved (§4); null → DCIM/Immich2 itself
}

// missing_assets.repository.dart
final immich2MissingAssetsRepositoryProvider = Provider<Immich2MissingAssetsRepository>(...);
class Immich2MissingAssetsRepository {
  Immich2MissingAssetsRepository(Drift db);
  Future<List<MissingAsset>> getMissing(String userId, {bool includeArchived = false}); // §3's query
  Future<int> countUnhashedLocal();   // phone photos still without a fingerprint (spec §3.7 warnings)
}

// hash_all.service.dart
final immich2HashAllServiceProvider = Provider<Immich2HashAllService>(...);
class HashAllProgress { final int total, processed, failed; bool get isDone; }
class Immich2HashAllService {
  Stream<HashAllProgress> hashAll(); // fingerprints every phone photo with no checksum, any album
}
```

- `hashAll()` emits `processed: 0` first, then after each batch (512 files), and a last event with `isDone`.
  Cancelling the subscription stops it (the native hasher is cancelled too); what was hashed stays saved. `failed`
  counts files the phone lists but can't read (they keep no checksum and are retried on the next scan). If the system
  stops the native hasher (another cancel), the stream closes without an `isDone` event; `countUnhashedLocal()` says
  what is left. Any other native error ends the stream with that error.
- The scan is: upstream's remote and local sync, then `hashAll()`, then `getMissing(currentUser.id, includeArchived:)`
  and `countUnhashedLocal()` (more than 0 → spec §3.7's "not fingerprinted yet / couldn't be read" box).
- Neither touches `backupSelection` or any backup table.

Upstream files touched (each a one-line hook):

- `pages/common/settings.page.dart` (`SettingSection`, beside `freeUpSpace`): a `serverToPhone` section, its title,
  subtitle, icon and page, so it opens like Free Up Space through upstream's settings sub-page route.
- `routing/router.dart`: register the Preview page's route with `_authGuard, _duplicateGuard`, as upstream's
  `CleanupPreviewRoute`.
- `widgets/common/app_bar_dialog/app_bar_dialog.dart` (beside "Free up space", `:96-102`): the "Server → phone" entry.
- `scripts/immich2_name.py` `APP_KEYS` if a new translation names the app; new strings go to `i18n/en.json` under
  `immich2_` keys (other languages fall back to English until translated).

**Nothing in the backup or upload path changes** (`backup.repository.dart`, `foreground_upload.service.dart`,
`background_upload.service.dart`, `background_worker.service.dart`, the Kotlin `BackgroundWorker`): see §6.

## 3. "On the server, not on the phone": by checksum, never by name

1. **Bring both sides up to date** (when the user taps *Check*): run upstream's remote sync (the same call the app
   makes on start) and local sync (`domain/services/local_sync.service.dart`), so the drift tables mirror the server and
   MediaStore.
2. **Hash every local asset** that has no checksum yet, in every device album, not only the backup albums (upstream
   hashes only those, so a phone photo in an album not backed up would otherwise look "missing" and be downloaded
   twice). This uses upstream's native hasher in batches (`HashService` with the asset ids, `kBatchHashFileLimit` 512)
   and writes through `LocalAssetRepository.updateHashes`, so the checksums are the same ones backup uses. Assets in
   no backup album are hashed but **not** added to backup: `backupSelection` is untouched. First run on a large phone
   takes minutes; progress is shown, and later checks only hash new photos.
3. **Missing = remote assets with no local asset of the same checksum**:

   ```sql
   SELECT rae.* FROM remote_asset_entity rae
   WHERE rae.owner_id = :me                         -- the user's own assets (partners' are out, see below)
     AND rae.deleted_at IS NULL                      -- not in the server's trash
     AND rae.visibility IN (timeline [, archive])    -- not hidden (motion parts) or locked
     AND rae.library_id IS NULL                      -- external libraries have no content hash
     AND NOT EXISTS (SELECT 1 FROM local_asset_entity lae WHERE lae.checksum = rae.checksum)
   ORDER BY rae.created_at DESC                      -- taken date, newest first
   ```

   - Names are never compared: the same photo renamed is the same checksum; two photos called `IMG_0001.JPG` are two
     checksums.
   - Live photos: the still's row is listed; its motion part (`livePhotoVideoId`, visibility `hidden`) travels with it.
   - Stacks: every asset of a stack is its own file and is listed on its own, grouped under the stack's primary.
   - Partner and shared-album assets (other `ownerId`s) are left out: they are not the user's library, and saving them
     would let backup upload them as the user's own (§6).
   - Local assets that are still unhashed (hashing interrupted) make the result uncertain: the screen says how many and
     offers to finish hashing before downloading.
   - **Limited access** (Android 14's "selected photos only", `READ_MEDIA_VISUAL_USER_SELECTED` without
     `READ_MEDIA_IMAGES`/`VIDEO`): MediaStore returns only the chosen items, so local sync misses real copies and the
     list over-reports. The check refuses to run under limited access and asks for full access (spec §3.7). Source:
     W1's study, `docs/study/local-library-and-matching.md` §4.
   - **Skipped files**: local sync drops MediaStore rows whose file path doesn't exist
     (`android/.../sync/MessagesImplBase.kt:166`: removed SD card, cloud-backed files), which can hide real copies.
     The check counts those skips and shows a warning above the list (spec §3.7). Not yet tried on a device.
   - **Hash bytes vs upload bytes** (W1's study, `backup-flow.md` §11, inference): the hasher reads the original
     through its content URI while upload reads the file path; if they ever differ (location redaction), checksums
     won't match. The download's fingerprint check (spec §3.5, "file differs") would surface it; to be tried on a
     device when the feature is built.

## 4. Where downloads land

- **MediaStore**, through photo_manager's `saveImageWithPath` / `saveVideo` (as upstream's download), with
  `relativePath` = `DCIM/Immich2` by default (a plain folder name without the "²", which some file managers and
  computers show badly). It shows in the phone's gallery as the album "Immich2".
- **Server albums recreated** (always, Herbert's request): an asset in a server album goes to
  `DCIM/Immich2/<album name>`; one in no album to `DCIM/Immich2`. The album comes from `RemoteAlbumAssetEntity` joined
  to `RemoteAlbumEntity` for the asset's own albums (owned or shared with the user); with several, the first by
  `RemoteAlbumEntity.createdAt` (stable across checks), saved once. Folder names: characters MediaStore or FAT refuse
  (`/ \ : * ? " < > |` and control characters) become `_`, leading dots and trailing spaces/dots are removed, an empty
  result becomes "Album"; two albums whose cleaned names match (case-insensitively, as FAT compares) get " (2)", " (3)"
  in `createdAt` order. The mapping album id → folder is stored, so a renamed server album keeps its folder for items
  already downloaded and new downloads follow the new name. Assets already on the phone are never moved.
- The **original** is downloaded (`edited=false`): its bytes match the server's checksum, which is what links it to the
  server asset and keeps it from being uploaded again. For an edited asset the screen says the original is downloaded.
- The **taken date** is passed as `creationDate` (`fileCreatedAt`), so the gallery sorts it where it belongs, not at
  "today" (upstream's single download does not, `download.service.dart:79-116`).
- Transport: `background_downloader` like upstream (`download.repository.dart`), with its own task group
  `immich2_server_to_phone`; it resumes, retries, and posts the Android progress notification ("Immich²: downloading 3
  of 120"). Like upstream's own download it has no Wi-Fi or charging rule (Herbert's rule: no settings upstream
  lacks).
- Live photos on Android: the still and the motion video are saved as two files (upstream's Android download keeps
  only the still).

## 5. After each download

1. Save into MediaStore (§4), delete the temporary file.
2. Run local sync for the new MediaStore row and hash it (upstream's `DownloadAction` does the same,
   `download.action.dart:32-47`).
3. **Verify**: the new local checksum must equal the server checksum. Then it appears as a merged asset (cloud + phone)
   in the timeline, and drops off the missing list. On a mismatch the item is marked failed ("saved, but the file
   differs from the server's") and the file is kept, not deleted.

## 6. Why a downloaded asset is never uploaded again (and backup stays unchanged)

Backup uploads a local asset only when **no remote asset owned by the user has the same checksum**
(`backup.repository.dart:82-114`). A downloaded original of the user's own asset has, after §5's hashing, exactly the
server's checksum, so:

- if no `DCIM/Immich2` album (nor an album folder under it) is a backup album, the copies are never candidates;
- if the user does select one for backup, every file in it matches a remote checksum and is skipped; even if one slipped
  through, the server refuses a duplicate checksum for the same owner (`asset.repository.ts:681-693`).

That holds only because of two rules above: **originals only** (`edited=false`) and **own assets only** (partners'
assets would not match "owned by the user"). With both, the feature needs no change to the backup code and no list of
"downloaded, don't upload" ids. If the server copy is later deleted, the phone copy becomes an ordinary local photo and
backup treats it as new, as it would any other photo (the same as upstream's own download).

## 7. Tests

The first two are in `mobile/test/medium/immich2/` (`missing_assets_repository_test.dart`, `hash_all_service_test.dart`).

- Unit: the missing-assets query against a drift test database (checksum match, renamed file, same name/different
  checksum, trashed, archived, hidden motion part, locked, external library, partner asset, unhashed local assets).
- Unit: backup candidates after a simulated download stay empty (the §6 guarantee), with upstream's
  `backup.repository` unchanged.
- On the emulator against the local test server (test account, free test media): check → select → download → the
  phone gallery has the files with the right dates, the timeline shows them merged, a second check lists nothing, and a
  backup run uploads nothing.
