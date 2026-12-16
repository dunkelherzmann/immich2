# What the app already does with server-only assets

Immich Android v3.4.2. Paths are relative to `mobile/`; `K/` stands for
`android/app/src/main/kotlin/app/alextran/immich/`. **[S]** source, **[A]** shipped APK, **[R]** seen at runtime,
**[I]** inference. These are the parts the "download what's missing" feature can build on.

## Viewing

- The URLs (`lib/utils/image_url_builder.dart:5-21`) are `/assets/{id}/thumbnail?size=thumbnail|preview&edited=…`,
  `/assets/{id}/original?edited=true` (default) and `/assets/{id}/video/playback` [S].
- Thumbnails and full images are fetched natively (`K/images/RemoteImagesImpl.kt:262-268`). The app uses Cronet
  (shipped as `libcronet.143.0.7445.0.so` [A]), or OkHttp when a client certificate is set. There is a 1 GiB disk
  cache (`K/core/HttpClientManager.kt:80`, `:320-322`) [S].

## Download (single and many)

- The **Download** action is in `lib/presentation/actions/download.action.dart:13-48`. It keeps only the server
  assets among those selected, hands them to `DownloadRepository.downloadAllAssets`, and about 1 s later re-reads the
  phone's library and hashes new files (`:39-44`) [S].
- **Where it appears:**
  - In the viewer it shows only when the asset is on the server and not on the phone, outside the locked folder
    (`lib/utils/action_button.utils.dart:102-105`) [S], in its ⋮ menu [R].
  - In multi-select sheets (timeline, archive, favourites, partner, album, locked folder) it is always listed and acts
    on the server items in the selection (`general_bottom_sheet.widget.dart:82` and siblings) [S].
- **Already a bulk download** (`lib/repositories/download.repository.dart:70-132`) [S]:
  - It makes one `background_downloader` task per asset: task id = server id, URL = original with `edited=true`,
    auth headers, file name = original file name, grouped as image or video.
  - It skips anything that isn't server-only.
  - It queues the tasks with `enqueueAll`.
  - On Android a motion photo is one file. iOS splits it into the still and a `.MOV`.
- **Queue** (`lib/main.dart:115-124`): at most 6 at a time, 6 per host, 3 per group. A foreground service is used above
  256 MB. The notifications carry progress bars and come from i18n keys (`lib/utils/bootstrap.dart:16-31`). The
  manifest has the downloader's job service and pause/resume/cancel receivers [S][A].
- **In-app progress**: a floating indicator on the timeline and viewer, and a "download info" page listing tasks
  with cancel (`lib/providers/asset_viewer/download.provider.dart:6-79`,
  `lib/presentation/pages/download_info.page.dart`) [S].
- **Saving** (`lib/services/download.service.dart:79-116`) [S][A]: when a task finishes, the temp file goes into
  MediaStore through `photo_manager` (`saveImageWithPath` / `saveVideo`), with **`relativePath = 'DCIM/Immich'`**
  and title = original file name, and then the temp file is deleted. So downloads appear in a gallery folder called
  "Immich". The string `DCIM/Immich` is present in the shipped `libapp.so`.

## What happens afterwards (the gap the new feature must close)

- Nothing links the saved file to its server asset [S].
- It only becomes "on both" if both of these hold:
  - the DCIM/Immich folder is an album selected for backup, so it gets hashed (`hash.service.dart:48`), and
  - the saved bytes equal the server's original.
- Downloads ask for `edited=true`. For an asset edited on the server, the file differs from the original and can
  never match [S] (`server/src/services/asset-media.service.ts:247-252`).
- Hence, by default, a downloaded photo keeps its cloud badge and its Download button [R], and a second download makes
  a duplicate [I]. Seen at runtime: the badge stayed until `DCIM/Immich` was picked for backup, and then the copy
  merged with no upload, so the saved bytes equaled the server's for a plain, unedited JPEG [R] (README.md, "Runtime").

## Other paths

- **Share** downloads server originals or previews to temporary files for the Android share sheet and doesn't save
  them to the gallery (`lib/repositories/asset_media.repository.dart:154-227`) [S].
- **Shared links** in the app only manage links. There is no "save to phone" from a shared link
  (`lib/services/shared_link.service.dart:37-102`) [S].
- **Widgets** fetch one image at a time for the home-screen widgets (`K/widget/ImageDownloadWorker.kt`,
  `ImmichAPI.kt`). These are not saved to the gallery [S].

## Building blocks for the spec (suggestions, not decisions)

- Reuse `downloadAllAssets` (queue, notifications, progress page, MediaStore save) rather than a new downloader.
- Consider `edited=false` so the saved file matches the server checksum and merges. dunkelherzmann decides which version he
  wants: edited or original.
- After download, make sure the target folder gets hashed, so the item leaves the "missing" list without needing a
  backup selection.
