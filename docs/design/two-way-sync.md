# Restore from Server

How Immich²'s "Restore from Server" check fits into upstream's v4.0.0 code. The user-facing behaviour is in
`SPECIFICATION.md` §3; this file says where the code goes and why. Line numbers are from v3.4.2 (b6b4b80) and may have
moved in v4.0.0; every hook listed here was carried into v4.0.0. Paths are under
`android/lib/` unless they start with `android/` (from the repository's root). Upstream keeps this app in `mobile/`
and the Rust library in `native/`; `docs/upstream-merge.md` says how its releases are merged.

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
- **Hashing**: native SHA-1 → base64 (`android/android/.../sync/MessagesImplBase.kt:407-460`), the same format as the server.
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

New code lives in new files under `android/lib/immich2/server_to_phone/`, so upstream rebases stay easy:

| Part | File | Does |
|---|---|---|
| Model | `immich2/server_to_phone/missing_asset.model.dart` | A remote asset missing on the phone: id, checksum, name, type, size, taken date, album names, live-photo id |
| Query | `immich2/server_to_phone/missing_assets.repository.dart` | §3's query over the drift tables (no network), written with drift's Dart query builder rather than a `.drift` file: upstream's `build.yaml` generates drift code only under `data/db/` and `infrastructure/repositories/`, so a `.drift` file here would need an upstream edit |
| Hashing | `immich2/server_to_phone/hash_all.service.dart` | Hashes the local assets that have no checksum yet, in every device album (§3) |
| Download | `immich2/server_to_phone/download.service.dart`, `download_paths.dart`; Kotlin `app/alextran/immich/immich2/Immich2MediaStore.kt` | Queue on upstream's download transport, saving into MediaStore, verification (§4, §5); folder names and album → folder; the taken date kept in MediaStore |
| Settings | `immich2/server_to_phone/settings.dart` | Include archived, when the last scan finished and how many phone photos it couldn't read, as rows of upstream's settings table (`settingsEntity`) under `immich2*` keys; upstream's `SettingsRepository` reads only its own `SettingsKey` names and skips them, so `settings_key.dart` stays untouched |
| State | `immich2/server_to_phone/server_to_phone.provider.dart` | The scan (permission check, upstream's remote and local sync, `hashAll()`, `getMissing`), its result and warnings, shared by the page and the Preview; leaving both cancels a running scan. The last result is read again from the database when the page opens |
| Page | `immich2/server_to_phone/server_to_phone_settings.dart` | A Settings section page built like upstream's `widgets/settings/free_up_space_settings.dart`, from upstream widgets and strings (`SPECIFICATION.md` §3); mockup in `design/` |
| Preview | `immich2/server_to_phone/server_to_phone_preview.page.dart` (`@RoutePage()`) | The list, like upstream's `CleanupPreview` but on upstream's `Timeline` with a fading sliver app bar; selection and the Download action from upstream's multiselect and bottom sheet; Download calls the download service's `checkSpace` (not enough room: a toast, the selection kept), ends the selection and awaits `download`: saved and gone items leave the list (an empty list closes the Preview), a file that differs shows an error toast; progress through upstream's download page and notification |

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
  MissingAssetAlbum? get firstAlbum;        // where it is saved (§4); null → DCIM itself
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

// download.service.dart
final immich2DownloadServiceProvider = Provider<Immich2DownloadService>(...);
enum Immich2DownloadStatus { saved, differs, failed, gone, cancelled }
class Immich2DownloadResult {
  final int count;    // items saved and checked: "{count} downloaded to DCIM, in {albums} albums"
  final int albums;   // distinct phone albums they went to; DCIM itself counts as one
  final Map<String, Immich2DownloadStatus> statuses; // by MissingAsset.id, every item passed in
}
class Immich2NotEnoughSpaceException implements Exception { final int neededBytes, freeBytes; }
class Immich2DownloadService {
  Future<void> checkSpace(List<MissingAsset> assets); // throws Immich2NotEnoughSpaceException, queues nothing
  Future<Immich2DownloadResult> download(List<MissingAsset> assets);
}
```

- The page calls `checkSpace()` first (error toast and the selection stays on the exception), then clears the
  selection and awaits `download()`. `download()` also first checks free space (the sum of the sizes plus the largest file's temporary copy) and throws
  `Immich2NotEnoughSpaceException` with nothing queued (spec §3.7: the selection stays). It then queues every item and
  completes when each has ended; by then local sync has run and the new files carry their fingerprints, so a fresh
  `getMissing()` no longer lists the saved ones.
- Statuses (spec §3.7): `saved` leaves the list; `differs` ("Saved, but the file differs from the server's copy") keeps
  the file and the item stays listed; `failed` (network or server error after 3 retries, or the phone refused the file)
  and `cancelled` (✕ on upstream's task tile) stay listed, and Download again retries them; `gone` (404, "No longer
  on the server") leaves the list. A live photo is `saved` only when its still and its video both are.
- An item already being downloaded is not queued twice: a second `download()` waits for the same task.
- Downloads that finish while the app is closed are saved and checked the next time the service is created (the
  page reads its provider), with no result: nobody waits for them.

- `hashAll()` emits `processed: 0` first, then after each batch (512 files), and a last event with `isDone`.
  Cancelling the subscription stops it (the native hasher is cancelled too); what was hashed stays saved. `failed`
  counts files the phone lists but can't read (they keep no checksum and are retried on the next scan). If the system
  stops the native hasher (another cancel), the stream closes without an `isDone` event; `countUnhashedLocal()` says
  what is left. Any other native error ends the stream with that error.
- The scan is: upstream's remote and local sync, then `hashAll()`, then `getMissing(currentUser.id, includeArchived:)`
  and `countUnhashedLocal()` (more than 0 → spec §3.7's "not fingerprinted yet / couldn't be read" box).
- Neither touches `backupSelection` or any backup table.

Upstream integration points (see also §8):

- `pages/common/settings.page.dart` (`SettingSection`, beside `freeUpSpace`): a `serverToPhone` section, its title,
  subtitle, icon and page, so it opens like Free Up Space through upstream's settings sub-page route.
- `routing/router.dart`: register the Preview page's route with `_authGuard, _duplicateGuard`, as upstream's
  `CleanupPreviewRoute`.
- `widgets/common/app_bar_dialog/app_bar_dialog.dart` (beside "Free up space", `:96-102`): the "Restore from Server" entry.
- `android/android/.../MainActivity.kt` (`registerPlugins`, so the background engine has it too): `Immich2MediaStore.setUp`,
  the channel that keeps a copy's taken date (§4; code in `android/android/.../immich2/Immich2MediaStore.kt`).
- `widgets/common/app_bar_dialog/server_update_notification.dart`: "App update is available" shows no button (upstream's
  Update opened the official app's Play Store page; Immich² has no store page); "Server update is available" keeps
  View, the Immich server's releases.
- `android/android/app/build.gradle` (release build type): `versionNameSuffix '-immich2'`, so a release reports 4.0.0-immich2
  (`docs/design/release.md`).
- `pages/common/settings.page.dart` (after What's new, in both layouts): `Immich2UpdateCard`, the Check for updates
  row ("Updating itself" below). On phones it goes in the `ListView`'s children, not through `settings.add`: that list
  is a `List<SettingsCard>` at run time, so adding another widget type throws and leaves the page grey.
- `pages/common/tab_shell.page.dart` (`initState`): the daily check at start, `immich2CheckForUpdates(byHand: false)`.
- `android/android/.../MainActivity.kt` (`registerPlugins`): `Immich2Installer.setUp`, the APK checks and Android's installer.
- `android/android/app/src/main/AndroidManifest.xml`: `REQUEST_INSTALL_PACKAGES`, so Android lets the app hand an update to
  its installer once the user allows installs from Immich².
- `android/android/app/build.gradle` (release build type): the release number from `IMMICH2_RELEASE_NUMBER` after
  `-immich2` (`3.4.3-immich2.2`), so the update check knows which release it is.
- `scripts/immich2_name.py` `APP_KEYS` if a new translation names the app; new strings go to `i18n/en.json` under
  `immich2_` keys, translated in `android/i18n-immich2/<language>.json` for every language upstream translates, which
  `immich2_name.py i18n` merges into the copy codegen reads (upstream's `i18n/*.json` stay untouched).

Upload selection and transport stay upstream's (§6). The Android worker also checks selected server albums (§8).
Individual downloads in `services/download.service.dart` use the DCIM root too.

## 3. "On the server, not on the phone": by checksum, never by name

1. **Bring both sides up to date** (when the user taps **Scan**): run upstream's remote sync (the same call the app
   makes on start) and local sync (`domain/services/local_sync.service.dart`), so the drift tables mirror the server and
   MediaStore.
2. **Hash every local asset** that has no checksum yet, in every device album, not only the backup albums (upstream
   hashes only those, so a phone photo in an album not backed up would otherwise look "missing" and be downloaded
   twice). This uses upstream's native hasher in batches (`HashService` with the asset ids, `kBatchHashFileLimit` 512)
   and writes through `LocalAssetRepository.updateHashes`, so the checksums are the same ones backup uses. Assets in
   no backup album are hashed but **not** added to backup: `backupSelection` is untouched. First run on a large phone
   takes minutes; progress is shown, and later scans only hash new photos.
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
     list over-reports. The scan refuses to run under limited access and asks for full access (spec §3.7). Source:
     `docs/study/local-library-and-matching.md` §4.
   - **Skipped files**: local sync drops MediaStore rows whose file path doesn't exist
     (`android/android/.../sync/MessagesImplBase.kt:166`: removed SD card, cloud-backed files), which can hide real copies.
     The scan counts those skips and shows a warning above the list (spec §3.7). Not yet tried on a device.
   - **Hash bytes vs upload bytes** (`backup-flow.md` §11, inference): the hasher reads the original
     through its content URI while upload reads the file path; if they ever differ (location redaction), checksums
     won't match. The download's fingerprint check (spec §3.5, "file differs") would surface it; still to be tried on
     a device.

## 4. Where downloads land

- **MediaStore**, through photo_manager's `saveImageWithPath` / `saveVideo` (as upstream's download), with
  `relativePath` = `DCIM` by default.
- **Server albums recreated**: an asset in a server album goes to
  `DCIM/<album name>`; one in no album to `DCIM`. The album comes from `RemoteAlbumAssetEntity` joined
  to `RemoteAlbumEntity` for the asset's own albums (owned or shared with the user); with several, the first by
  `RemoteAlbumEntity.createdAt` (stable across scans), saved once. Folder names: characters MediaStore or FAT refuse
  (`/ \ : * ? " < > |` and control characters) become `_`, leading dots and trailing spaces/dots are removed, an empty
  result becomes "Album"; two albums whose cleaned names match (case-insensitively, as FAT compares) get " (2)", " (3)"
  in `createdAt` order (then id), counted over all the user's albums so the numbering is the same on every scan
  (`download_paths.dart`). A renamed server album keeps its files where they were saved; new downloads follow the new
  name. Assets already on the phone are never moved.
- The **original** is downloaded (`edited=false`): its bytes match the server's checksum, which is what links it to the
  server asset and keeps it from being uploaded again. For an edited asset the screen says the original is downloaded.
- The **taken date** (`fileCreatedAt`) is kept, so the gallery sorts the copy where it belongs, not at "today"
  (upstream's single download does not, `download.service.dart:79-116`). photo_manager puts it in as `creationDate`
  (DATE_TAKEN), but MediaProvider re-scans the file when the write closes and its scanner takes an image's DATE_TAKEN
  only from EXIF, so a photo without an EXIF date lost it on the emulator (Android 16: `datetaken` NULL); apps can't
  write DATE_TAKEN afterwards. Where it is empty, galleries and upstream's local sync (`MessagesImplBase.kt`, the
  earlier of modified and added) use the file's modified date, so `Immich2MediaStore.kt` sets the saved file's modified
  date to the taken date and re-scans it (the bytes are untouched). A file with its own EXIF or video date keeps that.
- Transport: `background_downloader` like upstream (`download.repository.dart`), with its own task group
  `immich2_server_to_phone`, task ids `immich2_<asset id>` (`…_motion` for a live photo's video), each in its own
  temporary folder; it retries 3 times ("Waiting to retry") and posts upstream's notification ("Downloading media",
  "Download finished", configured like upstream's groups in `utils/bootstrap.dart`). Its status and progress updates are
  passed on to upstream's `DownloadService` callbacks, so upstream's download button and page (`downloadStateProvider`)
  show and cancel them, with no edit to upstream. Like upstream's own download it has no Wi-Fi or charging rule.
- Live photos on Android: the still and the motion video are saved as two files in the same folder, the video
  checked against its own (hidden) server asset's checksum (upstream's Android download keeps only the still). An
  Android motion photo (".MP" in its name) carries its video inside the still, so only the still is downloaded, as
  upstream does.
- Below Android 10 MediaStore takes no relative path: files land where photo_manager puts them, as with
  upstream's download.

## 5. After each download

1. Save into MediaStore (§4), delete the temporary file.
2. Fingerprint the saved copy with upstream's native hasher (by its new MediaStore id, so what is checked is the file
   as the phone stores it). That hasher cancels a call still running when a new one comes in (`HASH_CANCELLED`): the
   copies are fingerprinted one at a time, and one cancelled by upstream's own hash job is asked for again (5 times).
   On the emulator, copies saved at the same moment otherwise came back without a fingerprint and were marked
   "differs" though their bytes were the server's.
3. **Verify**: that fingerprint must equal the server checksum. When every item of the download has ended, upstream's
   local sync runs (once more if a sync already running missed the new rows) and the fingerprints are written to the
   new local assets (upstream's `DownloadAction` syncs and hashes too, `download.action.dart:32-47`, but its hashing
   covers only backup albums). Then it appears as a merged asset (cloud + phone)
   in the timeline, and drops off the missing list. On a mismatch the item is marked `differs` ("Saved, but the file
   differs from the server's copy") and the file is kept, not deleted.

## 6. Why a downloaded asset is never uploaded again (and backup stays unchanged)

Backup uploads a local asset only when **no remote asset owned by the user has the same checksum**
(`backup.repository.dart:82-114`). A downloaded original of the user's own asset has, after §5's hashing, exactly the
server's checksum, so:

- if no `DCIM` album (nor an album folder under it) is a backup album, the copies are never candidates;
- if the user does select one for backup, every file in it matches a remote checksum and is skipped; even if one slipped
  through, the server refuses a duplicate checksum for the same owner (`asset.repository.ts:681-693`).

That holds only because of two rules above: **originals only** (`edited=false`) and **own assets only** (partners'
assets would not match "owned by the user"). With both, the feature needs no change to the backup code and no list of
"downloaded, don't upload" ids. If the server copy is later deleted, the phone copy becomes an ordinary local photo and
backup treats it as new, as it would any other photo (the same as upstream's own download).

## 7. Tests

The unit tests are in `android/test/medium/immich2/` (`missing_assets_repository_test.dart`, `hash_all_service_test.dart`,
`download_service_test.dart`); the emulator run is `scripts/immich2-device-test.sh`
(`integration_test/immich2_server_to_phone_test.dart`), on the Mac's emulator or, through `scripts/linux.sh`, on the
Linux worker's against its own copy of the test server (`scripts/immich2-test-server.sh`).

- Unit: the missing-assets query against a drift test database (checksum match, renamed file, same name/different
  checksum, trashed, archived, hidden motion part, locked, external library, partner asset, unhashed local assets).
- Unit: backup candidates after a simulated download stay empty (the §6 guarantee), with upstream's
  `backup.repository` unchanged.
- Unit: folder names and album → folder, the path, taken date and original URL of each download, verification
  (match, differs, a fingerprint cancelled by another caller), failed / 404 / cancelled / refused items, live photos,
  not enough space, a second download of an item in flight, downloads left from a closed app.
- On the emulator against the local test server (test account, free test media): scan → select → download → the
  phone gallery has the files with the right dates, the timeline shows them merged, a second scan lists nothing, and a
  backup run uploads nothing; a photo force-deleted on the server is gone from the next scan; then every saved copy is
  pulled and compared byte for byte with the original.
- On the emulator, `scripts/emulator-stop-test.sh`: what the phone wrote just before its run was killed is still there
  after the next boot. `scripts/emulator.sh` flushes the phone's disk before every stop and keeps the emulator out of
  its run's process group, so a killed run can't take the phone's last writes with it.

## 8. Automatic downloads for selected albums

The Photos action in `immich_sliver_app_bar.dart` opens the same Settings section as the account and Settings
rows. Its dashboard shares the Backup cards, options route and battery guidance in `pages/backup/backup.page.dart`.
The footer opens download activity. The manual scan remains available below the switch.

`album_sync.provider.dart` reads one account's selection and switch together. The foreground trigger lives in
`providers/background_sync.provider.dart`. The Android path in `domain/services/background_worker.service.dart`
combines retry requests from both directions. Each run checks gallery access, fingerprints and MediaStore coverage
before scheduling missing originals in batches of twelve. Android may defer background work. A disabled switch
prevents the next batch. A failed transfer stays missing for the next run. Check temporary bytes before publishing
to MediaStore and recheck local content so an earlier scan cannot create a second copy.
Upstream's own unit test of that worker (`android/test/domain/services/background_worker_service_test.dart`) gives
`albumSyncProvider` an `AlbumSync` with no user, which returns at once: its tests have no gallery plugin, and they
check upstream's uploads and album linking, not ours.

## Utilities and the DCIM destination

The Library quick access list in `presentation/pages/library.page.dart` opens Utilities.
`routing/router.dart` uses the existing authentication and duplicate-route guards.
`services/api.service.dart` creates the duplicates client with the same signed-in API client.
The three screens live under `immich2/utilities/`. Large files sorts synced originals by file size
after filtering by owner, with the same 250 results as the server's default. Location pages through the timeline and uses the existing picker and
asset service. Both limit results to the user's own timeline. Duplicate review uses the server's groups.
The standard viewer's `services/download.service.dart` also saves new originals directly to DCIM.
Existing folders stay where they are.

The Android foreground engine in MainActivity.kt registers MediaFingerprint for manual, read-only duplicate scans. See design/similarity.md. It has no background sync hooks.

## Updating itself

`SPECIFICATION.md`, "Updating itself". The code is in `immich2/update/`, with no upstream code reused or changed beyond
the hooks above:

- `release.dart`: the pure parts, unit-tested in `test/medium/immich2/update_test.dart` against a stubbed GitHub
  answer and installer: the tag compare (`v3.4.3-immich2.2` → 3, 4, 3, 2; a tag without `-immich2`, such as
  upstream's, is never newer), GitHub's answer, the one `.apk` asset, and `immich2CheckApk`: the SHA-256 GitHub
  publishes (when it does), the package `com.dnklhrzmnn.immich2` and the running app's own, and the same set of
  signing certificates as the running app.
- `update.service.dart`: asks `api.github.com/repos/dunkelherzmann/immich2/releases/latest` (GET only, a User-Agent
  naming the app), downloads the APK into the app's own cache while hashing it, checks it, and deletes it whatever
  happens. When it last checked and the skipped version are rows of upstream's settings table, as in §2.
- `update_dialog.dart`: the Settings row, the check at start (release builds, once a day) and the dialogs, as
  Immich's `ConfirmDialog`.
- Kotlin `immich2/Immich2Installer.kt`: reads an APK's or the running app's package and certificates (SHA-256 of each
  current signer, `GET_SIGNING_CERTIFICATES`, or `GET_SIGNATURES` where Android reads none from an archive), and
  installs through a `PackageInstaller` session whose status comes back to a receiver registered at run time, so the
  manifest needs no receiver. Android's own prompts (allowing installs from Immich², then the update) are the user's.
- On the emulator: `scripts/immich2-update-test.sh` against `scripts/immich2_update_mock.py`, a local stand-in for
  the releases API, with test builds that ask it instead of GitHub (`IMMICH2_UPDATE_URL`).
