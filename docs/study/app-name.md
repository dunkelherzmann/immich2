<!-- Study of Immich Android v3.4.2 for Immich²: every place the app shows its own name. Checked against the shipped APK (README.md). -->
# Where the Immich Android app (v3.4.2) shows its own name "Immich"

Paths are relative to the repo root. Grep was case-insensitive.

**Confirmed in the shipped APK:** `res/values/strings.xml` has `app_name` = "Immich" (from the `build.gradle` resValue); the manifest carries the six hard-coded "Upload to Immich" / "View in Immich" labels. **Seen at runtime:** the launcher label "Immich", the "immich" wordmark on the server-URL and login screens, and the Settings row "What's new — See what's new in Immich".

## Raw counts (case-insensitive "immich")

| Area | Hits |
|---|---|
| mobile/android/app/src (Kotlin, manifests, res) | 150 (almost all `package app.alextran.immich` and imports) |
| mobile/android fastlane + metadata (store listing) | 12 |
| mobile/lib | 3543 across 531 files (almost all `package:immich_mobile/` imports and `Immich*` class names) |
| mobile/test, integration_test | 807, 74 |
| mobile/pubspec.yaml, flutter_native_splash.yaml | 7, 3 |
| i18n/en.json | 72 hits on 59 lines; 41 top-level string keys plus 5 nested groups |
| i18n/*.json (all 89 files, including en.json) | 3357 hits; 72 files contain it |
| mobile/assets | 0 in file contents; 18 files have "immich" in their names |

Only a few dozen of these are user-visible. The sections below list them.

---
## (A) User-visible name occurrences (must change)

### A1. Android native

| Where | Exact text | Notes |
|---|---|---|
| mobile/android/app/build.gradle:45 | `resValue "string", "app_name", "Immich"` | This is the launcher label. `AndroidManifest.xml:28` has `android:label="@string/app_name"`. There is no `app_name` in `strings.xml`, only this resValue. There are no product flavors. |
| mobile/android/app/build.gradle:77 | `resValue "string", "app_name", "Immich PR ${prNumber}"` | Release builds with the `PR_NUMBER` env var set. |
| mobile/android/app/src/debug/AndroidManifest.xml:8 | `android:label="Immich-Debug"` | Debug builds. It overrides the label with `tools:replace`. |
| mobile/android/app/src/main/AndroidManifest.xml:67, 73, 81, 86 | `android:label="Upload to Immich"` (4 intent-filters: SEND, SEND_MULTIPLE, and so on) | Shown in the share sheet. |
| mobile/android/app/src/main/AndroidManifest.xml:93, 100 | `android:label="View in Immich"` (image and video VIEW filters) | Shown in "Open with". Comments at lines 92 and 99 say "Allow Immich to act as...". |
| mobile/android/app/src/main/res/values/strings.xml:6 | `See memories from Immich.` (`memory_widget_description`) | Widget picker. |
| mobile/android/app/src/main/kotlin/app/alextran/immich/widget/PhotoWidget.kt:102 | `"Log in to your Immich server"` | Hard-coded. It is widget text and names the server, so it is arguably (C), but it reads as the app. |
| mobile/android/app/src/main/kotlin/app/alextran/immich/widget/configure/RandomConfigure.kt:147 | `"You must log in inside the Immich App to configure this widget."` | Hard-coded. This one names the app, so change it. |
| mobile/android/fastlane/metadata/android/en-US/title.txt:1 | `Immich` | Play Store title. |
| mobile/android/metadata/en-US/title.txt:1 | `Immich` | F-Droid title. |
| mobile/android/fastlane/metadata/android/en-US/short_description.txt:1 | `This is a client app for the self-hostable Immich Server` | Store text. It refers to the server (see C). |
| mobile/android/fastlane/metadata/android/en-US/full_description.txt:1, 17 | `...self-hostable Immich Server...`, `immich cli tools` | Store text. Both refer to the server or CLI (see C). |
| mobile/android/metadata/en-US/full_description.txt:1, 3 | `client app for Immich Server...`, `Github URL: https://github.com/immich-app/immich` | Same. |

The other `values*` folders (`values-night`, `values-v31`, `values-night-v31`) only hold `styles.xml`. No other strings contain the name. The notification channel names are generic: "Uploads and downloads", "Background backup", and the channel descriptions. `BackgroundWorker.kt` takes its notification title from Dart, and there is no literal "Immich" there.

Launcher icons are the logo only, with no wordmark: `mipmap-*`, `ic_launcher_foreground.xml`, and `assets/immich-logo*.png`. They are still branding. The splash `drawable*/android12splash.png` and `splash.png` are generated from `assets/immich-splash*.png`, which is also the logo.

### A2. Dart (mobile/lib)

| Where | Exact text | Notes |
|---|---|---|
| lib/main.dart:285 | `title: 'Immich'` (MaterialApp) | Used as the Android recents/task title on some OS versions. |
| lib/pages/common/splash_screen.page.dart:52 | `title: 'Immich'` (MaterialApp) | Same. |
| lib/services/download.service.dart:82, 103 | `'DCIM/Immich'` (Android relativePath) | Downloaded files go to a folder the user sees in the gallery. Renaming moves new downloads to a new folder. |
| lib/services/immich_logger.service.dart:44 | `'${tempDir.path}/Immich_log_$dateTime.log'` | Name of the shared log file. |
| lib/services/immich_logger.service.dart:72 | `subject: "Immich logs $dateTime"` | Share sheet subject. |
| lib/widgets/settings/beta_sync_settings/sync_status_and_actions.dart:77 | `text: 'Immich Database Export'` | Share sheet text. |
| lib/widgets/common/app_bar_dialog/app_bar_dialog.dart:217-224 | `showLicensePage(...)` with no `applicationName` | The licence page shows the Flutter default, which is the app title from `MaterialApp`, so it changes automatically with the `title` fixes. Optionally pass `applicationName` explicitly. |
| lib/widgets/forms/login/login_form.dart:184, 186 | `demo@immich.app`, `https://demo.immich.app` | This is the demo-login prefill, a project service (see C). |
| lib/widgets/settings/networking_settings/endpoint_input.dart:121 | `hintText: 'http(s)://immich.domain.com'` | Example host hint. Optional. |

There is no `applicationName`, `AboutDialog`, or notification title literal in Dart. The background_downloader notifications in `lib/utils/bootstrap.dart:21-36` use only i18n keys with no name. The Dart user agent is not set separately (see B).

### A3. Wordmark images and assets

The wordmark is baked into raster and vector images. Each needs redrawing as "Immich²".

| File | Used by |
|---|---|
| mobile/assets/immich-text-dark.png, immich-text-light.png (2587x645 wordmark) | `ImmichTitleText` (lib/widgets/common/immich_title_text.dart:12). It is used on the splash page (splash_screen.page.dart:70), the login form (login_form.dart:600), and the app-bar dialog (app_bar_dialog.dart:61). |
| mobile/assets/immich-logo-inline-dark.svg, -light.svg (and the .png versions, 3038x742) | The sliver app bar title, `immich_sliver_app_bar.dart:95`. This is the main timeline header, so it is the most visible one. |
| mobile/assets/feature_message/open_in_immich.webp | "Open in Immich" what's-new card. It may show the name. |
| mobile/assets/immich-logo*.png/svg/json, immich-splash*.png, immich-logo-w-bg*.png | Logo and launcher icon only, no text. Changing them is optional branding. They are referenced by `flutter_native_splash.yaml:21,53` and `pubspec.yaml:153-156` (flutter_launcher_icons). Filenames can stay. |

### A4. i18n strings (mobile reads `../i18n/*.json` via easy_localization; `mobile/mise.toml:187` generates the loader from `-S ../i18n`)

`i18n/en.json` has 41 top-level keys plus 5 nested groups that contain "Immich". Many are web or admin only.

**23 keys are used by mobile/lib**, so they are visible in the app:

- `advanced_settings_proxy_headers_subtitle`
- `background_location_permission_content`
- `backup_controller_page_background_battery_info_message`
- `cleanup_confirm_description`
- `cleanup_step4_summary`
- `delete_dialog_alert`
- `delete_dialog_alert_local`
- `delete_dialog_alert_local_ios`
- `delete_dialog_alert_local_non_backed_up`
- `empty_trash_confirmation`
- `immich_logo` ("Immich Logo")
- `location_permission_content`
- `manage_media_access_subtitle`
- `notification_enabled_list_tile_content`
- `ocr_body`
- `open_in_immich_body`
- `open_in_immich_title` ("Open photos in Immich")
- `passkeys_on_server`
- `passkeys_on_server_description`
- `reset_sqlite_done`
- `sync_upload_album_setting_subtitle`
- `upload_to_immich` ("Upload to Immich ({count})", used at lib/pages/share_intent/share_intent.page.dart:61)
- `whats_new_settings_subtitle`

Most of these mean the **app** (for example "Immich must always have precise location access", "Immich uses notifications", "Allow the Immich app to manage media"), so they should say Immich². Some mean the **server** ("available on the Immich server", `passkeys_on_server*`, `delete_dialog_alert` "deleted from Immich"). See C.

**18 keys are not used in mobile/lib** (web or server only): `asset_offline_description`, `buy`, `maintenance_description`, `my_immich_description`, `my_immich_title`, `obtainium_configurator_instructions`, `official_immich_resources`, `purchase_*` (5 keys), `recently_added_description`, `search_type_description`, `support_*` (2 keys), `version_announcement_message`, `welcome_to_immich`. Leave them alone for an app-only fork. The `welcome_to_immich` key is not referenced in mobile.

The nested admin groups (en.json lines 46-409) are web admin screens, so mobile does not show them.

**Other locales:** `i18n/` holds 89 JSON files (89 including `en.json`), of which 72 contain "Immich", 3357 hits in total. The name is almost always kept as the Latin word "Immich", but declension and transliteration appear (for example Cyrillic or CJK renderings). A mechanical replacement of "Immich" with "Immich²" works for Latin-script languages. Check inflected languages (Slavic, Finnish, Hungarian, Turkish, and so on) and non-Latin scripts by hand. Of the locales, `upload_to_immich` is in 54, `open_in_immich_title` in 46, `welcome_to_immich` in 58.

Easiest approach: change `en.json` and run a scripted replace on the other locales. Weblate or Crowdin will keep overwriting translated files, so a fork should rewrite via a script in its build, or accept the English fallback by dropping the key from other locales.

### A5. pubspec and splash

- mobile/pubspec.yaml:1 `name: immich_mobile` (not visible). pubspec.yaml:2 `description: Immich - selfhosted backup media file on mobile phone` is not shown to users.
- mobile/flutter_native_splash.yaml has no text. It references image files only (lines 13, 21, 53).
- Android `ic_launcher` and the splash are logo-only.

---
## (B) Technical identifiers (not visible, but matter for installing next to the official app)

| Identifier | Where | What changing it affects |
|---|---|---|
| `applicationId "app.alextran.immich"` | android/app/build.gradle:40 | Must change so the fork installs beside the official app and does not replace it, since the same signing key would be needed to update it. A new id means a new app: fresh data, a new Play listing, no upgrade path from the official build. Debug uses `.debug` and PR builds use `.pr<N>` as suffixes already, so it is a separate id then. `immich2` is a good fit. |
| `namespace 'app.alextran.immich'` and the Kotlin `package app.alextran.immich` | build.gradle:81; every Kotlin file (about 45); proguard-rules.pro:39; manifest `android:name=".ImmichApp"`; res/xml/random_widget.xml:8 (`android:configure="app.alextran.immich.widget.configure.RandomConfigure"`); lib/constants/constants.dart:39-40 (widget receiver FQCNs) | The namespace and Kotlin package may stay as they are. `applicationId` can differ from namespace. If the package is renamed, then the pigeon-generated code, proguard, `random_widget.xml`, and `constants.dart` receivers all need to follow. Lower risk to leave it unchanged. Fastlane `Appfile` package_name must match the new `applicationId`. |
| Content provider authorities | None are declared in `AndroidManifest.xml` of the app. Libraries that add providers use `${applicationId}`, which resolves per build. Check the merged manifest after the id change. | Nothing hard-coded to change. |
| `immich://` URL scheme | AndroidManifest.xml:106-112; main.dart:200 (`scheme == "immich"`); widgets `ImageDownloadWorker.kt:111`, `PhotoWidget.kt:52`, `Model.kt:83` (`immich://asset?id=`); ios Info.plist:103 | Two apps claiming `immich://` produce a chooser dialog. Change to `immich2://` in all three places, or the widget taps may open the official app. |
| OAuth callback `app.immich:/oauth-callback` | AndroidManifest.xml:148 (flutter_web_auth_2 CallbackActivity); lib/services/oauth.service.dart:6, 10, 39-40 | The redirect URI is registered on the **server** or IdP (the Immich server OAuth setting "Mobile redirect URI override", default `app.immich:///oauth-callback`). If the scheme changes, OAuth login on existing servers breaks until the admin adds it. Keeping `app.immich` means a chooser dialog with the official app installed beside. A compromise is to keep it and document it, or make it configurable. |
| `my.immich.app` app links (autoVerify) | AndroidManifest.xml:114-136 (hosts `my.immich.app`, paths `/`, `/albums/`, `/people/`, `/memory`, `/photos/`); main.dart:202 | Verification uses `https://my.immich.app/.well-known/assetlinks.json`, which lists the official package id and signing cert. A fork with another `applicationId` is **not verified**, so links open in the browser or show a disambiguation dialog. It can never be verified without controlling that host. Either drop the filter, or point to the fork's own domain with its own assetlinks.json. |
| User agent | android/.../core/HttpClientManager.kt:56 `immich-android/${BuildConfig.VERSION_NAME}`; ios URLSessionManager.swift:56 `immich-ios/<ver>`. Dart has no separate one. | Visible to the server and proxy logs only. The server may use it for session device labels. Changing it is harmless but gives a different "device" label. Keep it unless the fork wants to be distinguished. |
| Cookie names | HttpClientManager.kt:66-68 `immich_access_token`, `immich_is_authenticated`, `immich_auth_type` | Must match the **server** (auth cookies). Do not change. |
| Prefs/store names | HttpClientManager.kt:58-62 `immich.ssl`, `immich.client_cert`, `immich.request_headers`, `immich.server_urls`, `immich.cookies`; `Immich::BackgroundWorker` (BackgroundWorkerPreferences.kt:9); `Immich::MediaManager` (MessagesImpl30.kt:21) | Private per-app, so no clash with the official app. Safe to leave. |
| WorkManager unique names, tags | BackgroundWorkerApiImpl.kt:53-58 (`immich/BackgroundWorkerV1`, `.../RetryV1`, `.../MediaObserverV1`, `.../PeriodicBackgroundWorkerV1`, engine cache `immich::background_worker::engine`, tag `immich/retryWhenConnected`) | Per-app, no clash. Leave. |
| Notification channel id | BackgroundWorker.kt:61 `immich::background_worker::notif` | Per-app. Leave. A rename would create a new channel and drop the user's channel settings. |
| Dart entry URI | BackgroundWorker.kt:114 `package:immich_mobile/domain/services/background_worker.service.dart` | It follows the pubspec `name: immich_mobile`. Renaming the Dart package changes every import (3543 hits) and this string. Leave it. |
| Database and log file names | lib/data/data_controller.dart:26, 38, 56; splash_screen.page.dart:142; sync_status_and_actions.dart:53, 66 (`immich`, `immich_logs`, `immich.sqlite`) | Inside the app's private storage. No clash. Leave. |
| `constants.dart:45-47` | `kImmichAppStoreLink`, `kImmichPlayStoreLink` (`...id=app.alextran.immich`), `kImmichLatestRelease` | Used by `server_update_notification.dart`. The Play link is to the official app, so a fork would update to the official one. Point to the fork's own release page. |
| iOS equivalents (not Android) | ios/Runner/Info.plist:9-10 (`app.alextran.immich.background.*`), :103 scheme | Out of scope here. Listed for completeness. |

Debug and PR builds already use `.debug` / `.pr<N>` suffixes on the id, so the project's own tooling tolerates id changes.

---
## (C) Mentions that refer to the Immich server or project (arguably keep "Immich")

- Store text: "client app for the self-hostable Immich Server" (fastlane `short_description.txt:1`, `full_description.txt:1`; `android/metadata/.../full_description.txt:1,3`), `immich cli tools` and the npm link (`full_description.txt:17`), and the GitHub URL.
- Dart or Kotlin text about the server: `PhotoWidget.kt:102` "Log in to your Immich server"; i18n `passkeys_on_server*` (the "Immich server"), `delete_dialog_alert_local*` ("available on the Immich server"), `delete_dialog_alert`, `empty_trash_confirmation`, `sync_upload_album_setting_subtitle` ("albums on Immich"), `backup_controller_page_background_battery_info_message` (the app, so change), `cleanup_confirm_description` (the app finding assets; Immich² is the product so it likely changes).
- URLs: `https://docs.immich.app` (app_bar_dialog.dart:194), `https://github.com/immich-app/immich` (app_bar_dialog.dart:203; constants.dart:47; splash_screen.page.dart:177 issues), `https://discord.immich.app/` (splash_screen.page.dart:171), `https://tiles.immich.cloud/v1/style/*.json` (server_info.provider.dart:25-26, the map tiles), `demo.immich.app`, `my.immich.app`, `/.well-known/immich` (api.service.dart:141, 155, a server discovery endpoint that must stay), App Store id `immich/id1613945652`.
- Server-compatible protocol strings: `/.well-known/immich`, the auth cookie names, and the OpenAPI client under `mobile/openapi` and `packages/`. They must not change.
- The i18n keys not used by mobile (list in A4) and the whole of `i18n/*.json` admin or web text.
- Code identifiers: `ImmichApp`, `ImmichAPI`, `ImmichPlugin`, `immich_mobile`, `immich_ui`, `ImmichLogger`, and so on (about 3000 hits). They are not visible. Leave them to keep upstream merges simple.

---
## Suggested minimal change set for "Immich²" (Android)

1. `build.gradle`: `app_name` becomes "Immich²" (line 45), "Immich² PR ${prNumber}" (77). Debug manifest label becomes "Immich²-Debug". Set a new `applicationId` (for example `app.alextran.immich2`), and update fastlane `Appfile` and `constants.dart:46`.
2. `AndroidManifest.xml`: the 6 intent-filter labels, 2 comments, and `strings.xml` `memory_widget_description`.
3. The two Kotlin widget strings (`PhotoWidget.kt:102`, `RandomConfigure.kt:147`).
4. Dart: 2 `MaterialApp(title:)`, the DCIM folder (2), log file name and subject, and the DB-export text. Optionally add `applicationName` to `showLicensePage`.
5. i18n: change the 23 mobile-visible keys, scripting the other locales. Decide which "server" mentions stay.
6. Redraw `immich-text-*.png`, `immich-logo-inline-*.svg/png` and the `open_in_immich.webp` card.
7. Decide the URL scheme and the OAuth redirect (needs a server-side setting), and whether to drop or replace the `my.immich.app` links.
8. Store metadata `title.txt` in both metadata folders.
