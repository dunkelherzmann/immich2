<!-- Study of Immich Android v3.4.2 for Immich². Written from source (tag commit b6b4b80); key claims re-checked by hand (README.md). -->
# Immich mobile v3.4.2: the Android upload/backup flow, from source

Scope: `mobile/` at commit `b6b4b80 chore: version v3.4.2` (`mobile/pubspec.yaml:5` = `3.4.2+3040299`).
All paths below are relative to `mobile/` unless they start with `~` or `../`. "Code shows" = read directly in the
cited lines. "Inference" = my reading of how pieces combine, not a single line that says it.
Third-party code was read from the local pub cache (`~/.pub-cache/hosted/pub.dev/photo_manager-3.9.0`, version pinned
in `pubspec.lock:1368-1375`).

---

## 0. Which path v3.4.2 uses on Android

**Code shows**
- There is no legacy backup code left. `lib/services/` has no `backup*.dart` or `background.service.dart`
  (listing of `lib/services/`: only `background_upload.service.dart`, `foreground_upload.service.dart` touch
  uploads). No Isar, `workmanager` or `flutter_background_service` dependency in `pubspec.yaml` (grep empty);
  Isar survives only in comments (`lib/domain/models/user.model.dart:37`, `lib/domain/services/store.service.dart:15`).
- The legacy settings are only migrated into the new settings store: `lib/utils/migration.dart:231-237`
  (`legacyEnableBackup -> backupEnabled`, `legacyUseWifiForUploadVideos -> backupUseCellularForVideos`,
  `legacyUseWifiForUploadPhotos -> backupUseCellularForPhotos`, `legacyBackupRequireCharging`,
  `legacyBackupTriggerDelay`, `legacySyncAlbums`); legacy key ids in `lib/domain/models/store.model.dart:25-30`.
- The only backup path is the drift-based ("beta timeline") one: `BackupRepository` on the drift DB
  (`lib/infrastructure/repositories/backup.repository.dart:11-115`), `ForegroundUploadService`
  (`lib/services/foreground_upload.service.dart`), `BackgroundWorkerBgService`
  (`lib/domain/services/background_worker.service.dart`), Kotlin `background/BackgroundWorker.kt`.
  The resume handler is literally named `_handleBetaTimelineResume` (`lib/providers/app_life_cycle.provider.dart:97,116`).
- On Android every upload (foreground, background, manual, share intent) goes through
  `ForegroundUploadService` -> `UploadRepository.uploadFile` (plain `http` multipart over the native OkHttp client).
  `BackgroundUploadService` (background_downloader `UploadTask`s) is used only on iOS: its only entry,
  `startBackupWithURLSession`, is called only inside `if (CurrentPlatform.isIOS)`
  (`background_worker.service.dart:295-298`, `backup.provider.dart:259-284`); `startForegroundBackup` cancels it only
  on iOS (`backup.provider.dart:139-141`). Grep for `uploadBackupCandidates|enqueueTasks|getUploadTask` finds no other caller.

**Inference**: the request's "legacy path (lib/services/backup*.dart, background_service)" does not exist in
v3.4.2; it was removed before this tag. Section 12 says briefly what is left of the iOS-only background_downloader path.

---

## 1. Triggers

### 1.1 App start (cold start / splash)
- `main()` locks the background worker first: `BackgroundWorkerLockService(...).lock()` (`lib/main.dart:62`).
- After first frame: `backgroundWorkerFgServiceProvider.enable()` **unconditionally** (not gated on backup being
  on) and, on Android, `saveNotificationMessage("Uploading media", "Checking for new assets…")`
  (`lib/main.dart:244-256`; strings `../i18n/en.json:2333` and `:655`).
- Splash `resumeSession()` (`lib/pages/common/splash_screen.page.dart:306-368`): after endpoint resolve and
  `saveAuthInfo`, it runs `syncLocal(full: true)` and `syncRemote()` in parallel (`:345-348`); if remote sync
  succeeded it runs in parallel `hashAssets().then(_resumeBackup)`, `_resumeBackup` (immediately) and
  `syncCloudIds` (`:352-359`); else only `hashAssets` (`:361`). Then `syncLinkedAlbum` if `backup.syncAlbums` (`:364-366`).
- `_resumeBackup` starts `startForegroundBackup(currentUser.id)` only if `backup.enabled`
  (`splash_screen.page.dart:394-410`; the iOS-only defer at `:403-406` does not apply to Android).

### 1.2 App resume
- `handleAppResume` -> `_performResume` -> (if authenticated) `setOpenApiServiceEndpoint`, `getServerVersion`,
  websocket connect, `_handleBetaTimelineResume` (`lib/providers/app_life_cycle.provider.dart:67-102`).
- `_handleBetaTimelineResume` (`:116-163`): lock worker (`:117`), wait 500 ms (`:120`), cancel stale resume syncs
  (`:127`), then `syncLocal(full: Android ? true : ...)` — **on Android every resume is a full local sync** (`:135`) —
  in parallel with `syncRemote` (`:133-142`). On remote-sync success: `hashAssets().then(_resumeBackup)` +
  `_resumeBackup()` + `syncCloudIds` (`:145-152`); otherwise only `hashAssets` (`:154`). Then `syncLinkedAlbum` if
  `backup.syncAlbums` (`:157-159`).
- `_resumeBackup` = `startForegroundBackup` when `backup.enabled` and a current user exists (`:165-177`).
- Resume is skipped if the app was never paused (`:75-79`).

**Inference**: `_resumeBackup` runs twice per resume/start (once right away with whatever is already hashed, once
after hashing). The second call cancels the first: `startForegroundBackup` calls `stopForegroundBackup` when a
token exists (`backup.provider.dart:127-129`), so the worker pool restarts with a fresh candidate list.

### 1.3 App pause / detach
- Pause: unlock worker (`app_life_cycle.provider.dart:209`), `stopForegroundBackup(reason: "the app being sent to the
  background")` and websocket disconnect (`:221-226`). Detach: unlock (`:234`).
- So foreground uploads stop when the app leaves the foreground; the WorkManager worker takes over (1.6).

### 1.4 Manual start on the Backup page
- Backup page init: `getBackupStatus`, `syncRemote`, `getBackupStatus` again (`lib/pages/backup/backup.page.dart:51-64`).
- Toggle button writes `backupEnabled` (`lib/presentation/widgets/backup/backup_toggle_button.widget.dart:42-54`),
  then `onStart` = `startBackup()` which runs `syncRemote` if not yet done, refreshes counts, and calls
  `startForegroundBackup` only if remote sync did not fail (`backup.page.dart:85-104`). `onStop` =
  `stopForegroundBackup(reason: "backup button toggled off")` (`:142-145`).
- Backup page keeps the screen on (`WakelockPlus.enable()` `backup.page.dart:44`, disabled `:70`).

### 1.5 Settings / album selection changes
- Leaving album selection: if the total count changed, cancel+restart hashing, and if backup enabled stop the
  foreground run, `syncRemote`, then `startForegroundBackup` (`lib/pages/backup/backup_album_selection.page.dart:113-139`).
- Leaving Backup options after a cellular-setting change: snackbar "Network requirements changed, resetting backup
  queue" (`lib/pages/backup/backup_options.page.dart:53-55`, string `../i18n/en.json:1553`), stop, `syncRemote`,
  restart (`:57-68`).

### 1.6 Background: WorkManager (Kotlin)
Scheduling, `android/app/src/main/kotlin/app/alextran/immich/background/BackgroundWorkerApiImpl.kt`:
- `enable()` = `enqueueMediaObserver` + `enqueuePeriodicWorker` (`:22-25`). `configure(settings)` saves settings
  then re-enqueues both (`:31-35`). `disable()` cancels all four unique works (`:37-45`) — **no Dart caller**
  (`background_worker.service.dart:55-56` marks it `unused-code`; grep finds no call).
- Unique work names: `immich/BackgroundWorkerV1`, `immich/BackgroundWorkerRetryV1`, `immich/MediaObserverV1`,
  `immich/PeriodicBackgroundWorkerV1`; retry tag `immich/retryWhenConnected` (`:53-58`).
- **MediaStore content-change trigger** (`enqueueMediaObserver`, `:61-83`): one-time `MediaObserver` work with content
  URI triggers on `Images.Media.INTERNAL_CONTENT_URI`, `Images.Media.EXTERNAL_CONTENT_URI`,
  `Video.Media.INTERNAL_CONTENT_URI`, `Video.Media.EXTERNAL_CONTENT_URI`, all with descendants=true (`:64-67`);
  `setTriggerContentUpdateDelay(minimumDelaySeconds)` and `setTriggerContentMaxDelay(minimumDelaySeconds * 10)`
  (`:68-69`); `setRequiresCharging(requiresCharging)` (`:70`); policy `REPLACE` (`:77`).
  `MediaObserver.doWork` re-enqueues itself, then enqueues the backup worker only if `triggeredContentUris` is
  non-empty (`MediaObserver.kt:11-21`).
- **Periodic trigger** (`enqueuePeriodicWorker`, `:85-104`): `PeriodicWorker` every 1 hour with 15-minute flex,
  constraint only `requiresCharging` (`:87-98`), policy `UPDATE` (`:101`). It just enqueues the backup worker
  (`PeriodicWorker.kt:11-15`).
- **Backup worker** (`enqueueBackgroundWorker`, `:106-116`): one-time `BackgroundWorker`, constraint
  `setRequiresBatteryNotLow(true)` only (no network, no charging constraint), backoff EXPONENTIAL 1 min, policy `KEEP`.
- **Retry-when-connected worker** (`:118-134`): constraints `NetworkType.CONNECTED`, battery not low,
  `requiresCharging`; backoff EXPONENTIAL 1 min; tag `immich/retryWhenConnected`; policy `KEEP`.
- Settings persistence: SharedPreferences `Immich::BackgroundWorker`, keys `BackgroundWorker::minDelaySeconds`,
  `BackgroundWorker::requireCharging`, `BackgroundWorker::isLocked`, `BackgroundWorker::notificationTitle`,
  `BackgroundWorker::notificationMessage`; defaults 30 s, charging false, title "Uploading media", message
  "Checking for new assets…" (`BackgroundWorkerPreferences.kt:9-19`). A stored delay >= 1000 is divided by 1000
  (legacy milliseconds) (`:37`). Lock defaults to **true** (`:65-67`).
- WorkManager version 2.9.1 (`android/gradle/libs.versions.toml:6,30`); `minSdk = 26` (`android/app/build.gradle:41`).

Worker run (`BackgroundWorker.kt`):
- Only one instance at a time (`activeWorker` CAS, `:63,67-70`). Skips (returns success) if
  `isLocked && connectEngines > 0`, i.e. the main app engine is attached (`:72-76`; engine count in
  `BackgroundEngineLock.kt:16-19,44-55`). If the app attaches while a worker runs and the lock is set, the worker is
  cancelled (`BackgroundEngineLock.kt:21-30`, `BackgroundWorkerApiImpl.kt:142-148`).
- Creates notification channel, shows the notification (section 7), starts a headless `FlutterEngine`, caches it
  under `immich::background_worker::engine`, registers the app plugins and runs Dart entrypoint
  `package:immich_mobile/domain/services/background_worker.service.dart` / `backgroundSyncNativeEntrypoint`
  (`:78-118`). When Dart reports ready, calls `onAndroidUpload(maxMinutes = 20)` (`:132-134`).
- Result mapping (`:200-217`): Dart returns `needsRetry`. If `needsRetry` and this is not the retry-tagged worker,
  it enqueues the retry-when-connected worker and completes `success`; the retry worker itself returns
  `Result.retry()` (exponential backoff). Failure -> `onStopped()` -> `close()` -> Dart `cancel()` then
  `Result.failure()` (5 s fallback) (`:164-198`).

Dart side (`lib/domain/services/background_worker.service.dart`):
- Entrypoint `backgroundSyncNativeEntrypoint` boots domain (`Bootstrap.initDomain(shouldBufferLogs:false,
  disableStoreWatching:true)`) and `BackgroundWorkerBgService.init()` (`:360-367`). `init` loads translations,
  worker isolates, resolves endpoint, configures background_downloader, then `onInitialized()` (`:94-123`).
- `onAndroidUpload(maxMinutes)`: hash timeout 3 min if backup enabled else 6 min; backup timeout `maxMinutes - 1`
  = 19 min; `_optimizeDB()`; `_backgroundLoop` (`:125-135`).
- `_backgroundLoop` (`:186-224`): `_syncAssets` = local sync -> remote sync -> hash with timeout (`:315-338`). If
  remote sync failed: log "Remote sync did not complete successfully, skipping backup" and return `true` (retry)
  (`:196-199`). Else `_handleBackup`, with a timer that completes the cancellation token at 19 min (`:201-215`).
  Any exception -> return `true` (`:216-218`).
- `_handleBackup` (`:278-313`): returns false if backup disabled ("Backup is disabled. Skipping backup routine")
  or no current user; on Android calls `ForegroundUploadService.uploadCandidates(userId, token,
  useSequentialUpload: true)` counting `onError`; returns `failed > 0` (retry when at least one upload failed).

**Inference**
- Because `enable()` runs on every app start regardless of `backup.enabled` and `disable()` is never called, the
  MediaObserver and the hourly periodic worker are always scheduled; with backup off the worker still runs local
  sync, remote sync and hashing (6-minute hash budget) and only skips uploads.
- Charging only gates the observer and periodic triggers and the retry worker; the first backup worker itself has no
  charging constraint (`BackgroundWorkerApiImpl.kt:107`).
- **Trigger-delay bug-like behaviour**: the "background delay" slider only writes `SettingsKey.backupTriggerDelay`
  (`lib/widgets/settings/backup_settings/backup_settings.dart:270-284`) and never calls `configure()`. The value
  reaches Kotlin only when the charging switch is toggled, because `configure(requireCharging:)` fills the delay from
  settings (`background_worker.service.dart:45-53`, `backup_settings.dart:223-225`). Grep: no other `configure(` caller.
  So the native delay stays at its default 30 s (or the last value sent) until the charging switch changes.
  Slider values: 5 s, 30 s, 120 s, 600 s (`backup_settings.dart:240-245`); setting default 30
  (`lib/domain/models/config/backup_config.dart:13`). Settings section shown only on Android (`backup_settings.dart:29-34`).
- **"Wi-Fi only" is not a WorkManager constraint.** It is decided per asset in Dart from
  `NET_CAPABILITY_NOT_METERED` (section 5.4).

### 1.7 Boot
- **Code shows**: the app manifest declares no `BOOT_COMPLETED` receiver; it only declares WorkManager's
  `SystemForegroundService` with `foregroundServiceType="dataSync|shortService"`
  (`android/app/src/main/AndroidManifest.xml:35-40`) and widget receivers (`:157-179`).
- **Inference**: after reboot the schedule survives only through WorkManager's own persisted work and its library
  rescheduling (merged-manifest receivers, not in this repo). The next app start also re-enqueues both workers
  (`main.dart:246`). Whether content-URI-trigger work is restored after reboot without an app start is not
  settled by this source (open question).

### 1.8 Other upload entry points (manual, not "backup")
- Selected assets "upload" action -> `uploadManual` (worker pool of 3, **no Wi-Fi/cellular check**)
  (`lib/providers/infrastructure/action.provider.dart:194`, `foreground_upload.service.dart:141-156`), also
  `lib/presentation/actions/upload.action.dart:82` and upload-into-album `lib/domain/services/remote_album.service.dart:257`.
- Share intent ("Upload to Immich", `AndroidManifest.xml:67-90`) -> `uploadShareIntent`
  (`lib/providers/asset_viewer/share_intent_upload.provider.dart:66`, `foreground_upload.service.dart:158-190`):
  deviceAssetId = `p.hash(file.path)`, file times from `stat()` (`:173,441-454`).

---

## 2. Album selection

**Code shows**
- Android "albums" are MediaStore buckets: `getAlbums()` groups `MediaStore.Files` rows (images+videos only,
  `MEDIA_SELECTION` `sync/MessagesImplBase.kt:65-71`) by `BUCKET_ID`, name `BUCKET_DISPLAY_NAME` or
  "Internal Storage" when null (`:306-353`).
- Each album row has `backupSelection` enum `selected | none | excluded`, default `none`
  (`lib/domain/models/album/local_album.model.dart:6-25`). UI sets it via `selectAlbum/deselectAlbum/excludeAlbum`
  (`lib/providers/backup/backup_album.provider.dart:24-45`).
- Existing albums keep their selection during sync: `updateAll`'s conflict update omits `backupSelection`
  (`lib/infrastructure/repositories/local_album.repository.dart:154-165`). An album removed from the device is
  deleted from the DB only if its selection is `none` (`:74-76`).
- Candidate rule: asset is in at least one `selected` album AND not in any `excluded` album
  (`backup.repository.dart:83-105`; same rule in counts SQL `:46-59`). **Exclude wins.**
- On Android an asset belongs to exactly one bucket (comments `local_album.repository.dart:69-70,171`), so an
  include/exclude conflict cannot occur on Android in practice.
- "Recent"/"Recents" is only a label case in the Backup page summary: such an album name gets " (All)" appended
  (`lib/pages/backup/backup.page.dart:327-329`).

**Inference**
- Android has no "all photos"/Recents album from the native side (buckets only), so "back up everything" means
  selecting every bucket. A bucket created later (new app folder) starts at `none` and is **not** backed up until
  selected.

---

## 3. Local index and candidate query

### 3.1 Local sync (MediaStore -> drift)
- DB: SQLite `immich.sqlite` in the app documents dir (`lib/data/data_controller.dart:26`,
  `lib/data/db/main/database.dart:497-499`); logs in `immich_logs.sqlite` (`data_controller.dart:38`).
- `LocalSyncService.sync({full})` (`lib/domain/services/local_sync.service.dart:45-126`): optional trash sync
  (section 10) first; full sync if asked or `shouldFullSync()`; else delta via `getMediaChanges()`, then on
  Android re-reads every album's id list to detect deletions (`:80-92`), then `checkpointSync()` (`:113`).
- Android 11+ (`NativeSyncApiImpl30`, chosen in `MainActivity.kt:52-57`): full sync when `MediaStore.getVersion`
  changed (`sync/MessagesImpl30.kt:44-45`); delta = rows with `GENERATION_MODIFIED` or `GENERATION_ADDED` >
  stored generation per volume (`:62-101`); checkpoint stored in SharedPreferences `Immich::MediaManager`
  keys `MediaStore::getVersion`, `MediaStore::getGeneration` (`:21-23,47-56`). Android 8-10 (`MessagesImpl26.kt`)
  always full-syncs (`:11-13`).
- Per-asset fields read (`MessagesImplBase.kt:72-99,135-213`): `_ID` (becomes the local asset id), `DATA` path,
  `DISPLAY_NAME`, `DATE_TAKEN`, `DATE_ADDED`, `DATE_MODIFIED`, `MEDIA_TYPE`, `BUCKET_ID`, size, `DURATION`,
  `ORIENTATION`, `IS_FAVORITE` (API 30+), `_special_format` or MIME/XMP. Rows with blank name/bucket/path or whose
  `DATA` file does not exist are treated as invalid (=deleted) (`:163-170`). createdAt = DATE_TAKEN/1000 if > 0,
  else DATE_ADDED if modified <= 0, else min(modified, added) (`:178-183`). Motion photos detected via
  `_special_format == 2` or XMP containing `Camera:MotionPhoto` (`:234-299`).
- Upsert on Android: when `updatedAt` changed, the checksum is reset to NULL and the old checksum is kept in
  `previous_checksum` (`local_album.repository.dart:329-365`; column `lib/data/db/main/table/local/asset.dart:37-38`).

### 3.2 Candidate query (exact)
`BackupRepository.getCandidates(userId, onlyHashed: true)` (`backup.repository.dart:82-114`):
```
local_asset_entity lae WHERE
  EXISTS (local_album_asset_entity a WHERE a.album_id IN (albums with backup_selection = selected) AND a.asset_id = lae.id)
  AND NOT EXISTS (remote_asset_entity r WHERE r.checksum = lae.checksum AND r.owner_id = :userId)
  AND lae.id NOT IN (assets of albums with backup_selection = excluded)
  AND lae.checksum IS NOT NULL            -- onlyHashed (default true)
ORDER BY lae.created_at DESC
```
- Newest first. Only hashed assets are uploaded; unhashed ones are counted as "processing"
  (`backup.repository.dart:41`).
- No filter on remote `deleted_at`: an asset trashed on the server still counts as backed up (inference from the
  query; `remote_asset_entity.deleted_at` exists, `lib/data/db/main/table/remote/asset.dart:47`).
- Counts (`getAllCounts`, `:37-80`): total / remainder (no remote match) / processing (checksum NULL);
  backupCount = total - remainder (`backup.provider.dart:105-110`).

---

## 4. Dedupe by checksum

**Code shows**
- SHA-1 is computed **in Kotlin**: `NativeSyncApiImplBase.hashAsset` uses `MessageDigest.getInstance("SHA-1")` over
  the whole original stream in 2 MiB chunks, result Base64 `NO_WRAP` (`MessagesImplBase.kt:101,447-468`). The
  stream is `contentResolver.openInputStream(MediaStore.setRequireOriginal(uri))` on API 29+ (unredacted
  original, needs `ACCESS_MEDIA_LOCATION`, declared `AndroidManifest.xml:9`) (`:470-485`). Up to 16 hashes in
  parallel (`:53-54,418-428`). Errors per asset are returned, not thrown (`:463-467`).
- Dart `HashService.hashAssets` (`lib/domain/services/hash.service.dart:40-81`): only albums with
  `backupSelection == selected` are hashed (`local_album.repository.dart:60-65`), assets with `checksum IS NULL`,
  newest first (`:247-256`); batches of 512 on Android (`lib/constants/constants.dart:12`); trashed assets of
  selected albums also hashed when trash sync is used (`hash.service.dart:61-68`).
- Cache: the hash is stored in drift `local_asset_entity.checksum` (`local_asset.repository.dart:61-75`;
  indexed `table/local/asset.dart:8`). It is only recomputed when the row's `updatedAt` changes (3.1).
- Server existence is decided **locally**: candidate query joins `remote_asset_entity` by checksum + owner
  (`backup.repository.dart:98-104`). `remote_asset_entity` is filled by the sync stream (section 9) and by
  websocket `AssetUploadReadyV1/V2` events (`lib/providers/websocket.provider.dart:90-91`,
  `lib/domain/services/sync_stream.service.dart:340-381`).
- Second check right before upload: `getLocalAsset(asset.id)?.remoteId` (left join on checksum for the auth user,
  `local_asset.repository.dart:28-48`); if present the upload is skipped and treated as success
  (`foreground_upload.service.dart:259-263`).
- **No** call to `POST /assets/bulk-upload-check` and **no** `x-immich-checksum` header (grep for
  `checkBulkUpload|bulk-upload-check` in `lib` is empty; the spec offers the header,
  `../open-api/immich-openapi-specs.json` `POST /assets` parameters).
- Server-side duplicate: HTTP 200 ("Asset is a duplicate") and 201 are both success (spec responses;
  `lib/repositories/upload.repository.dart:97`).
- `deviceAssetId` = MediaStore `_ID` (`foreground_upload.service.dart:329`); `deviceId` = `StoreKey.deviceId`
  (`:325,330`), set at login from `FlutterUdid.consistentUdid` (`lib/providers/auth.provider.dart:147,159`).
  They are sent only for old servers (comment `:328`: "required by server v2.7.5 and below"); the v3.4.2
  `AssetMediaCreateDto` no longer lists them (spec properties: assetData, duration, fileCreatedAt, fileModifiedAt,
  filename, isFavorite, livePhotoVideoId, metadata, sidecarData, visibility; required assetData, fileCreatedAt,
  fileModifiedAt). They are not used for dedupe on the client.

---

## 5. The upload request

### 5.1 Request
`UploadRepository.uploadFile` (`lib/repositories/upload.repository.dart:60-130`):
- `POST {serverEndpoint}/assets` (`:69-74`), `MultipartRequest`; file part name `assetData`, streamed from
  `file.openRead()`, length `file.lengthSync()`, filename = originalFileName (`:79`).
- Form fields from `uploadSingleAsset` (`foreground_upload.service.dart:327-335`), in this order:
  `deviceAssetId`, `deviceId`, `fileCreatedAt` (asset.createdAt UTC ISO-8601), `fileModifiedAt`
  (asset.updatedAt UTC ISO-8601), `isFavorite` ("true"/"false"), `duration` (durationMs as string, "0" for photos),
  plus `livePhotoVideoId` when a motion part was uploaded (`:360-362`). `metadata` is iOS-only (`:365-378`).
  No `filename` form field on this path (only background_downloader tasks add it, `background_upload.service.dart:413`).
- File: `StorageRepository.getFileForAsset` -> photo_manager `AssetEntity.originFile`
  (`lib/infrastructure/repositories/storage.repository.dart:15-36`). On Android 11+ this is the real `DATA` path;
  only on Android 10 non-legacy it is a copy in app cache named `pm_<id>_o_<name>`
  (photo_manager `AndroidQDBUtils.kt:31-32,301-310`, `ScopedCache.kt:17,51-54`).
- Filename: `entity.titleAsync` (falls back to asset name) with the file path's extension, or the asset name's
  extension if the path has none (`foreground_upload.service.dart:321-324`, `lib/repositories/asset_media.repository.dart:80-96`).
- Headers: added by the native OkHttp interceptor: `User-Agent: immich-android/<versionName>`, every user custom
  header from settings, `Authorization: Basic` only if the URL has userinfo
  (`android/.../core/HttpClientManager.kt:56,362-374`); auth is the cookie `immich_access_token` (+
  `immich_is_authenticated`, `immich_auth_type`) from the persistent cookie jar (`:65-68,251-265`). Custom headers
  come from `appConfig.network.customHeaders` (`lib/services/api.service.dart:197-199`). OkHttp timeouts: connect 30 s,
  read 60 s, write 60 s (`lib/infrastructure/repositories/network.repository.dart:25-32`); max 64 requests/host,
  10 keep-alive connections (`HttpClientManager.kt:81-83,375-376`).

### 5.2 Live/motion photos
- Code path exists (`foreground_upload.service.dart:305-358`): upload motion video first with
  `visibility=hidden`, then the still with `livePhotoVideoId`.
- **Inference (from photo_manager source)**: never taken on Android, because `isLivePhoto` checks `subtype`, which
  is "Android: Always 0" (`~/.pub-cache/.../photo_manager-3.9.0/lib/src/types/entity.dart:442-448`). Android motion
  photos are uploaded as one JPEG file (video embedded); the server splits them.

### 5.3 Retries and errors
- One automatic resend if `ClientException` occurs before a response (`upload.repository.dart:86-93`); none for
  HTTP errors.
- Status not 200/201: 413 -> "Error(413) File is too large to upload"; else JSON `message`/`error`, else body,
  else "Upload failed with status N" (`:97-115`). Bad JSON on success -> "Failed to parse server response" (`:117-122`).
- Cancel -> `RequestAbortedException` -> cancelled; the service then stops the whole run (`shouldAbortUpload`)
  (`upload.repository.dart:123-125`, `foreground_upload.service.dart:394-395`).
- Error message exactly `"Quota has been exceeded!"` stops the run (`:405-407`).
- Missing file/entity -> `onError(localId, "Asset not found on device")` (`:252-254,265-269,298-303`; string
  `../i18n/en.json:611`).
- Failed assets stay candidates and are retried on the next run (inference from the query in 3.2). In the
  background a failure makes the worker request a retry (1.6).

### 5.4 Concurrency and cellular rules
- Foreground: worker pool of **3** concurrent uploads (`foreground_upload.service.dart:203-243`).
- Background worker: **sequential** (`useSequentialUpload: true`, `background_worker.service.dart:306`;
  `foreground_upload.service.dart:116-139`).
- Network check once per run: `ConnectivityApi.getCapabilities()`; "hasWifi" means `UNMETERED`
  (`foreground_upload.service.dart:97-99`; Kotlin `connectivity/ConnectivityApiImpl.kt:14-38`, unmetered =
  `NET_CAPABILITY_NOT_METERED` `:22,36`).
- Per asset: Wi-Fi required unless (video and `useCellularForVideos`) or (photo and `useCellularForPhotos`)
  (`foreground_upload.service.dart:469-478`); skipped assets are logged "Skipping upload for … because it requires
  WiFi" in background (`:131-135`). Defaults: both false = unmetered only (`backup_config.dart:10-11`).
- Manual and share-intent uploads ignore these rules (no `shouldSkip`, `:151-155,169-189`).
- Before each run photo_manager's file cache is cleared (`StorageRepository.clearCache` ->
  `PhotoManager.clearFileCache`, `storage.repository.dart:135-140`), which only deletes `pm_*` files in the app cache
  dir (photo_manager `ScopedCache.kt:57-64`).

---

## 6. After upload

**Code shows**
- Success callback -> `_handleUploadSuccess` -> `AssetService.stackEditedUpload(localId, remoteId, checksum)`
  (`foreground_upload.service.dart:424-431`, `lib/domain/services/asset.service.dart:205-218`): if the local asset's
  `previous_checksum` matches an existing remote asset of the auth user with a different id, it calls
  `POST /stacks` with `[newRemoteId, previousRemoteId]` (`asset.service.dart:210-213`,
  `lib/repositories/asset_api.repository.dart:47`); then stores the uploaded checksum as `previous_checksum`
  (`:216`). If the checksum was null it first fetches it with `GET /assets/{id}` (`:207`,
  `asset_api.repository.dart:75-77`).
- No local DB "uploaded" flag is written. The asset stops being a candidate once a matching
  `remote_asset_entity` row exists, which arrives via websocket `AssetUploadReadyV1/V2`
  (`websocket.provider.dart:90-91,190-230`) or the next `POST /sync/stream`.
- UI counters only: backupCount+1, remainder-1 (`backup.provider.dart:217-228`).
- Album sync ("Sync albums" setting, default false `backup_config.dart:14`):
  - Turning it on, or leaving album selection with it on, links each selected local album to a remote album of the
    same name owned by the user or creates one with `POST /albums` (`lib/domain/services/sync_linked_album.service.dart:72-130`,
    `backup_settings.dart:103-108`, `backup_album_selection.page.dart:55-73`).
  - `syncLinkedAlbums` adds every uploaded (checksum match, owner, not deleted) asset of the local album that is not
    yet in the remote album with `PUT /albums/{id}/assets` (`sync_linked_album.service.dart:40-70`,
    `lib/infrastructure/repositories/remote_album.repository.dart:479-509`).
  - Runs after app start/resume (1.1, 1.2), after each websocket upload-ready batch when enabled
    (`websocket.provider.dart:195-202,216-223`), and from the "Organize into albums" button (`backup_settings.dart:53-73`).
  - **Not** run by the Android background worker (`_backgroundLoop` has no linked-album step, `background_worker.service.dart:186-224`).

---

## 7. Notifications

**Code shows**
- Background worker only. Channel id `immich::background_worker::notif`, name "Background backup"
  (`BackgroundWorker.kt:61,85-90`, `android/app/src/main/res/values/strings.xml:12`), importance LOW; notification
  id 100 (`:62`), ongoing, only-alert-once, small icon `notification_icon`, title/text from prefs: "Uploading media" /
  "Checking for new assets…" (`:91-92,137-145`; Dart strings `main.dart:247-255`, `../i18n/en.json:2333,655`).
  Shown as a foreground service (`dataSync` on API 34+) only when the app ignores battery optimizations, else a
  plain notification (`:147-161`). Cancelled on completion (`:236`). It is not updated with progress.
- Foreground uploads show no system notification; progress lives in the Backup page state (`backup.provider.dart:181-257`).
- background_downloader notifications for `backup_group` / `manual_upload_group` ("Uploading media" / "Backing up your
  assets…", "Upload finished" / "Asset backup complete") are configured (`lib/utils/bootstrap.dart:33-45`,
  `../i18n/en.json:656,2322,654`) but only apply to background_downloader tasks, which Android backup does not
  create (inference from section 0).

---

## 8. Error handling summary
- Remote sync failure: foreground start is skipped (`app_life_cycle.provider.dart:145-155`, `backup.page.dart:99-102`);
  background returns retry (`background_worker.service.dart:196-199`).
- Hash failures per asset are logged and the asset stays unhashed (not uploaded) (`hash.service.dart:129-137`).
- Hash cancel code `HASH_CANCELLED` is swallowed (`hash.service.dart:69-73`).
- Background exceptions in the backup zone -> `needsRetry ?? true` (`background_worker.service.dart:279-313`).
- 19-minute background budget, 3-minute hash budget (1.6).
- Upload errors: section 5.3.

---

## 9. Server API endpoints the flow calls

| Endpoint | Where | Purpose |
|---|---|---|
| `GET /server/version` | `sync_stream.service.dart:61` (also `app_life_cycle.provider.dart:89`) | pick sync request types |
| `POST /sync/stream` (Accept `application/jsonlines+json`) | `lib/infrastructure/repositories/sync_api.repository.dart:37-74` | pull remote state incl. assets for dedupe |
| `POST /sync/ack` | `sync_api.repository.dart:19-21`, `sync_stream.service.dart:188` | ack each batch |
| `DELETE /sync/ack` | `sync_api.repository.dart:23-25`, `sync_stream.service.dart:107-148` | one-off resync migrations |
| `POST /assets` (multipart) | `upload.repository.dart:72-79` | the upload |
| `GET /assets/{id}` | `asset_api.repository.dart:75-77` | checksum when local checksum unknown |
| `POST /stacks` | `asset_api.repository.dart:47` | stack re-uploaded edited version with previous |
| `POST /albums` | `lib/repositories/album_api_repository.dart:23-24` | create linked album |
| `PUT /albums/{id}/assets` | `album_api_repository.dart:57` | add uploaded assets to linked album |
| socket.io at `{endpoint path}/socket.io` | `websocket.provider.dart:59-100` | `AssetUploadReadyV1/V2` etc. (foreground only) |

Paths and methods confirmed in `../open-api/immich-openapi-specs.json` (spec version 3.4.2); the Dart client is
generated into `generated/openapi` (`pubspec.yaml:56-57`), which is not checked in.
Not called: `POST /assets/bulk-upload-check`, `POST /assets/exist`.

---

## 10. What the flow never touches, and what does delete local files

**Code shows: backup path does not delete or modify local media on Android.**
- `uploadSingleAsset` deletes its files only `if (Platform.isIOS)` (temp exports) (`foreground_upload.service.dart:412-420`);
  the background_downloader completion delete is iOS-only too (`background_upload.service.dart:207-214`).
- Files are opened read-only (`file.openRead()` `upload.repository.dart:79`; hashing `openInputStream`
  `MessagesImplBase.kt:483`).
- `clearCache` only removes photo_manager `pm_*` cache copies in the app cache dir (5.4).

**Features that DO delete/trash local files** (all user-initiated or opt-in):
1. **Free up space** (Settings): `CleanupService.deleteLocalAssets` (`lib/services/cleanup.service.dart:36-55`,
   called from `lib/providers/cleanup.provider.dart:149`). Candidates: local assets older than a cutoff that have a
   remote asset with same checksum, owned by the user and not trashed on the server, minus iOS shared albums, kept
   albums, favourites option and media-type option (`local_asset.repository.dart` `getRemovalCandidates`, ~`:160-205`).
   Messaging-app folders kept by default (`cleanup.service.dart:57-69`).
2. **Delete from device / "delete local"** actions in the timeline/viewer (`lib/presentation/actions/delete.action.dart:220-270`,
   `lib/utils/action_button.utils.dart:81,120,184`).
3. **Move to locked folder** deletes the local copy permanently (`trash: false`)
   (`lib/presentation/actions/lock.action.dart:79-87`).
4. **"Manage local media" / sync trash (Android, opt-in, default false)**: `StoreKey.manageLocalMediaAndroid`
   (`lib/services/app_settings.service.dart:6`, toggle `lib/widgets/settings/advanced_settings.dart:29-86`), needs
   `MANAGE_MEDIA` (`AndroidManifest.xml:10`). When on:
   - remote sync moves to the device trash any local asset in a *selected* album whose remote copy was trashed or
     deleted on the server (`sync_stream.service.dart:207-226,507-560`), and restores ones restored on the server
     (`:533-541`);
   - local sync mirrors the device trash state (`local_sync.service.dart:48-55,358-398`);
   - **this runs inside the background worker too**, because `_syncAssets` calls both syncs
     (`background_worker.service.dart:315-321`).
   Mechanism: `AssetMediaRepository.deleteAll` -> photo_manager `android.moveToTrash` on API 31+, else
   `deleteWithIds` (permanent) (`lib/repositories/asset_media.repository.dart:40-57`).

**Server-side changes the backup flow makes besides creating assets**: `POST /stacks` for edited re-uploads (section 6)
and, with album sync on, `POST /albums` / `PUT /albums/{id}/assets`.

---

## 11. Other inferences worth keeping for a fork
- Assets deleted permanently on the server (`assetDeleteV1` removes the remote row, `sync_stream.service.dart:221-226`)
  stop matching and become candidates again, so they are re-uploaded if still on the phone (inference from 3.2).
- An edited local photo (new `DATE_MODIFIED`) gets a new checksum and is uploaded again as a new asset, then stacked
  with the old one (3.1 + section 6).
- The unmetered check is taken once at run start; switching from Wi-Fi to cellular mid-run does not stop the run
  (inference from `foreground_upload.service.dart:97-113`).
- File bytes for upload come via the `DATA` file path (photo_manager), while the hash uses the
  `setRequireOriginal` content URI; if they ever differ (e.g. location redaction through the file path) the server's
  checksum would not match the local one (inference; see open questions).

---

## 12. The other path, briefly (iOS-only background_downloader)
- `BackgroundUploadService` builds background_downloader `UploadTask`s: url `{endpoint}/assets`, headers
  `ApiService.getRequestHeaders()`, `fileField: 'assetData'`, fields `filename`, `deviceAssetId`, `deviceId`,
  `fileCreatedAt`, `fileModifiedAt`, `isFavorite`, `duration: '0'` (+ iOS `metadata`), group `backup_group`,
  `requiresWiFi` from the same cellular rules, priority 5, `retries: 3`, `taskId = asset id`
  (`lib/services/background_upload.service.dart:390-455`). Batches of 100 candidates (`:151-178`). Live photos: video
  task first (hidden), still in `backup_live_photo_group` priority 0 on completion (`:221-252,338-377`).
- Global config `holdingQueue (6, 6, 3)` and `runInForegroundIfFileLargerThan 256` MB is applied on Android too
  (`main.dart:115-124`, `background_worker.service.dart:102-111`) but unused by Android backup (inference).
- Logout cancels/reset its groups (`lib/providers/auth.provider.dart:105`, `background_upload.service.dart:183-194`).
