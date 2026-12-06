<!-- Study of Immich Android v3.4.2 for Immich². Written from source (tag commit b6b4b80) and checked against the shipped APK and a runtime run; see README.md for evidence and unknowns. -->
# Immich mobile v3.4.2 (Android) - feature inventory from source

Paths are relative to `mobile/` unless prefixed `i18n/`. Version: `pubspec.yaml:5` = 3.4.2+3040299. Android: applicationId `app.alextran.immich`, minSdk 26 (`android/app/build.gradle:40-41`).
Platform labels: **A+I** = Android and iOS, **A** = Android only, **I** = iOS only. Server-version gates are in `lib/domain/models/server_capability.model.dart:5-20`.

## 0. Which UI does v3.4.2 use? (new "beta" timeline vs legacy)

- There is no flag. v3.4.2 contains only the new Drift/SQLite-based UI. No Isar, no `betaTimeline` StoreKey, no legacy photos/asset-grid pages. `lib/pages/*` now holds only: backup, common (settings, splash, tab shell, logs, headers), library (folder, locked PIN, partner, shared_link), login, search/map (location picker), settings (sync status), share_intent. Everything else is in `lib/presentation/*` (the old "beta" pages). `rg betaTimeline` only finds method names `_handleBetaTimelineResume` (`lib/providers/app_life_cycle.provider.dart:116`) and `_betaTimelineFactory` (`lib/services/deep_link.service.dart:29`).
- Evidence the migration is one-way: `StoreKey` keeps only 8 live keys plus `legacy*` keys "migrated to the new metadata store" (`lib/domain/models/store.model.dart:9-62`); `migrateDatabaseIfNeeded` moves legacy keys into `SettingsKey` (`lib/utils/migration.dart:33-57,138-199`).
- Home tab = `MainTimelinePage` (misleadingly under `presentation/pages/dev/`), `lib/presentation/pages/dev/main_timeline.page.dart:10-49`.
- Settings storage (two layers): (1) `SettingsKey` enum -> `SettingsRepository` (Drift table `settings`, only non-default values stored; defaults from `defaultConfig = AppConfig()`), `lib/domain/models/settings_key.dart:10-82`, `lib/infrastructure/repositories/settings.repository.dart:57-92`, `lib/domain/models/config/app_config.dart:26-155`. (2) Legacy-style `StoreKey` + `AppSettingsEnum` for 4 flags, `lib/services/app_settings.service.dart:4-8`.

## 1. App shell, startup, routing

| Item | What / behaviour | Source | Plat |
|---|---|---|---|
| Bootstrap | Hybrid-composition MapLibre; EasyLocalization; Drift init; migration; worker-isolate pool; on failure shows `BootstrapErrorWidget` | `lib/main.dart:56-80` (hybrid composition `:59`, isolate pool `:67`) | A+I |
| Bootstrap error screen | Shows error+stacktrace; actions: copy error, Discord link, GitHub issues link, share logs, "Reset SQLite / clear app data" (confirm dialog, deletes DB `immich`) | `lib/pages/common/splash_screen.page.dart:34-285` | A+I |
| High refresh rate | `FlutterDisplayMode.setHighRefreshRate()` | `lib/main.dart:85-92` (call `:87`) | A |
| Edge-to-edge + nav-bar colour fix for SDK<=26 | | `lib/main.dart:160-190` | A |
| File downloader config | holding queue (6,6,3); runs in foreground service if file >256 MB (Android) | `lib/main.dart:119` (`Config.runInForegroundIfFileLargerThan, 256`) | A (foreground part) |
| Splash (route `/`, initial) | Resumes session: needs accessToken+serverUrl+serverEndpoint else logout+Login; resolves endpoint (local/external), `saveAuthInfo`, connects websocket, server info, `syncLocal(full)`+`syncRemote`, flush deferred view intent, hash assets, resume foreground backup, `syncCloudIds`, `syncLinkedAlbum` if enabled; then `replaceAll([TabShell, deepLink?])` | `lib/pages/common/splash_screen.page.dart:297-392` | A+I |
| Route guards | `AuthGuard` (sync token check, background `validateAccessToken`, 401 -> Login + clearLocalData); `DuplicateGuard`; `LockedGuard` (PIN/biometric) | `lib/routing/auth_guard.dart:20-70`, `lib/routing/locked_guard.dart:25-75`, `lib/routing/router.dart:99-111` | A+I |
| Tab shell | 4 tabs: Photos, Search, Albums, Library. Bottom `NavigationBar` (portrait) or `NavigationRail` (landscape); hidden during multiselect; back from tab!=0 returns to tab 0; tapping Photos while on Photos = scroll-to-top; tapping Search while on Search = focus field; selecting Albums refreshes; haptic click. Tabs 1-3 disabled in read-only mode | `lib/pages/common/tab_shell.page.dart:28-182`, `lib/constants/constants.dart:49-53` | A+I |
| Read-only mode | Toggle (Advanced setting, or long-press the profile avatar in app bar); disables Search/Albums/Library tabs, hides upload indicator, viewer action bars, forces navigation to main timeline | `lib/pages/common/tab_shell.page.dart:32-57`, `lib/widgets/common/immich_sliver_app_bar.dart:77,115-137`, `lib/providers/infrastructure/readonly_mode.provider.dart:15-25` | A+I |
| Feature-message ("What's new") dialog | Shown once after upgrade on the main timeline when `featureMessageSeenRelease` < current release; Skip / Next / OK | `lib/presentation/pages/dev/main_timeline.page.dart:22-37`, `lib/presentation/widgets/feature_message/feature_message_dialog.widget.dart:105-170`, `lib/domain/services/feature_message.service.dart:10` | A+I |
| Lifecycle | On resume: lock bg worker, cancel stale syncs, re-sync local+remote, linked album sync, hash, backup | `lib/providers/app_life_cycle.provider.dart:90-140`, `lib/main.dart:140-160` (observer: resume/inactive/pause/detached/hidden) | A+I |

### 1.1 Route table (every registered route; `lib/routing/router.dart`)

Guards: A=auth, D=duplicate, L=locked. "legacy/new" column: all are the current (new) UI; the page dir is given.

| Route (class) | Router line | Page file | Guards | Reachable from (UI) |
|---|---|---|---|---|
| `SplashScreenRoute` (initial `/`) | :118 | `lib/pages/common/splash_screen.page.dart:287` | - | app start |
| `LoginRoute` | :119 | `lib/pages/login/login.page.dart:12` | - | splash/logout/401 |
| `ChangePasswordRoute` | :120 | `lib/pages/login/change_password.page.dart` + `lib/widgets/forms/change_password_form.dart` | - | after login if `shouldChangePassword` (non-admin) |
| `TabShellRoute` -> children `MainTimelineRoute`, `SearchRoute` (maintainState:false), `LibraryRoute`, `AlbumsRoute` | :121-130 | `tab_shell.page.dart:20`, `presentation/pages/dev/main_timeline.page.dart`, `presentation/pages/search/search.page.dart`, `presentation/pages/library.page.dart`, `presentation/pages/album.page.dart` | A,D | bottom nav |
| `ProfilePictureCropRoute` | :131 | `presentation/pages/profile/profile_picture_crop.page.dart` | - | viewer kebab "Set as profile picture" |
| `SettingsRoute` | :132 | `lib/pages/common/settings.page.dart:89` | D | profile dialog; login screen "Settings" button (pre-login) |
| `SettingsSubRoute` (section) | :133 | `settings.page.dart:181` | D | settings list, profile dialog "Free up space", slideshow gear |
| `WhatsNewRoute` | :134 | `presentation/pages/feature_message/whats_new.page.dart` | D | Settings "What's new" |
| `AppLogRoute`, `AppLogDetailRoute` | :135-136 | `pages/common/app_log.page.dart`, `app_log_detail.page.dart` | D | login footer "Logs", profile dialog "App logs" |
| `FolderRoute` | :137 | `pages/library/folder/folder.page.dart` | A | Library "Folders" |
| `SharedLinkRoute`, `SharedLinkEditRoute` | :138-139 | `pages/library/shared_link/*.dart` | A,D | Library "Shared links"; album kebab; multi-select "Share link" |
| `MapLocationPickerRoute` (custom) | :140 | `pages/search/map/map_location_picker.page.dart` | A,D | Edit location (viewer/timeline) |
| `HeaderSettingsRoute` | :141 | `pages/common/headers_settings.page.dart` | D | Advanced > custom proxy headers |
| `ShareIntentRoute` | :142 | `pages/share_intent/share_intent.page.dart` | A,D | Android SEND/SEND_MULTIPLE intents |
| `PinAuthRoute` | :143 | `pages/library/locked/pin_auth.page.dart` | A,D | LockedGuard |
| `LocalMediaSummaryRoute`, `RemoteMediaSummaryRoute` | :144-145 | `presentation/pages/dev/media_stat.page.dart:~36,~120` | A,D | **no UI entry found** (dev pages; `rg` finds no push) |
| `BackupRoute` | :146 | `pages/backup/backup.page.dart` | A,D | app-bar backup indicator |
| `BackupAlbumSelectionRoute` | :147 | `pages/backup/backup_album_selection.page.dart` | A,D | Backup "Select" |
| `LocalTimelineRoute` | :148 | `presentation/pages/local_timeline.page.dart` | A,D | On-this-device album tap |
| `MainTimelineRoute` (also top-level) | :149 | - | A,D | scroll-to-date, backup asset detail |
| `RemoteAlbumRoute` | :150 | `presentation/pages/remote_album.page.dart` | A | Albums, deep links, "Appears in" |
| `AssetViewerRoute` (fade, opaque:false) | :151-163 | `presentation/widgets/asset_viewer/asset_viewer.page.dart` | A,D | any thumbnail tap, deep link, view intent |
| `MemoryRoute` | :164 | `presentation/pages/memory.page.dart` | A,D | memory lane, memories list, deep link |
| `FavoriteRoute`, `TrashRoute`, `ArchiveRoute` | :165-167 | `presentation/pages/{favorite,trash,archive}.page.dart` | A,D | Library tiles; Search quick link (Favorites) |
| `LockedFolderRoute` | :168 | `presentation/pages/locked_folder.page.dart` | A,L,D | Library "Locked folder" |
| `VideoRoute` | :169 | `presentation/pages/video.page.dart` | A,D | Search quick link "Videos" |
| `LibraryRoute` (top-level duplicate) | :170 | | A,D | |
| `AssetSelectionTimelineRoute` | :171 | `presentation/pages/asset_selection_timeline.page.dart` | A,D | create album / add photos |
| `PartnerDetailRoute` | :172 | `presentation/pages/partner_detail.page.dart` | A,D | Library partner tiles |
| `RecentlyTakenRoute`, `RecentlyAddedRoute` | :173-174 | `presentation/pages/recently_{taken,added}.page.dart` | A,D | Search quick links |
| `LocalAlbumsRoute` | :175 | `presentation/pages/local_album.page.dart:14` | A,D | Library "On this device" |
| `CreateAlbumRoute` | :176 | `presentation/pages/create_album.page.dart` | A,D | Albums "+" |
| `PlaceRoute`, `PlaceDetailRoute` | :177-178 | `presentation/pages/place{,_detail}.page.dart` | A,D | Library "Places" |
| `UserSelectionRoute` | :179 | `presentation/pages/user_selection.page.dart` | A,D | album "add users" |
| `PartnerRoute` | :180 | `pages/library/partner/partner.page.dart` | A,D | Library "Partners" |
| `UploadDetailRoute` | :181 | `pages/backup/upload_detail.page.dart` | A,D | Backup "View details" |
| `SyncStatusRoute` | :182 | `pages/settings/sync_status.page.dart` | D | Settings "Sync status" |
| `PeopleCollectionRoute`, `PersonRoute` | :183-184 | `presentation/pages/people_collection.page.dart`, `person.page.dart` | A,D / A | Library "People"; viewer people chip; deep link |
| `BackupOptionsRoute` | :185 | `pages/backup/backup_options.page.dart` | A,D | Backup gear |
| `AlbumOptionsRoute` | :186 | `presentation/pages/album_options.page.dart` | A,D | album kebab "Options" |
| `MapRoute` | :187 | `presentation/pages/map.page.dart` | A,D | **only** Places page map header (`place.page.dart:97`) |
| `EditImageRoute` | :188 | `presentation/pages/edit/edit.page.dart` | - | viewer bottom bar "Edit" |
| `ActivitiesRoute` | :189 | `presentation/pages/activities.page.dart` | A,D | album chat icon; viewer chat icon; deep link `immich://activity` |
| `BackupAssetDetailRoute` | :190 | `pages/backup/backup_asset_detail.page.dart` | A,D | Backup "remainder" card |
| `AssetTroubleshootRoute` | :191 | `presentation/pages/asset_troubleshoot.page.dart` | A,D | "Troubleshoot" action (needs Advanced > troubleshooting) |
| `DownloadInfoRoute` | :192 | `presentation/pages/download_info.page.dart` | A,D | floating download-status button (`download_status_floating_button.widget.dart:38`) |
| `CleanupPreviewRoute` | :193 | `presentation/pages/cleanup_preview.page.dart` | A,D | Free-up-space "Preview" (`free_up_space_settings.dart:179`) |
| `SlideshowRoute` | :194 | `presentation/pages/slideshow.page.dart` | A,D | viewer kebab "Slideshow"; album app bar |
| `MemoryListRoute` | :195 | `presentation/pages/memory_list.page.dart` | A,D | Library "Memories" card |
| `RedirectRoute('*' -> '/')` | :198 | | | unknown deep links |

## 2. Screens: what they show and every action

### 2.1 Login (`lib/pages/login/login.page.dart`, `lib/widgets/forms/login/login_form.dart`) A+I
| Element | Behaviour | Source |
|---|---|---|
| Step 1 server URL | URL field (hint `login_form_endpoint_hint`), validation `normalizeAndValidateServerUrl`; "Next" -> `validateServerUrl` (resolves `/api` endpoint, punycode), then fetches server features/config | `login_form.dart:48-49,97-175,475-500` |
| "Settings" button (pre-login) | opens Settings (networking, headers, client cert etc.) | `login_form.dart:495-498` |
| Step 2 | Shows server URL; password form (email + password, autofill) if `features.passwordLogin`; OAuth button (label = server `oauthButtonText` or "OAuth") if `oauthEnabled`; "Login with passkey" if passkey store enabled; "login disabled" text if none; "Back" | `login_form.dart:126-131,505-575` |
| Password login | `login()`; if `shouldChangePassword && !isAdmin` -> ChangePassword page | `login_form.dart:277-325` |
| OAuth login | PKCE (code verifier/challenge, state), `flutter_web_auth_2`, redirect `app.immich:///oauth-callback` | `login_form.dart:327-418`, `lib/services/oauth.service.dart:6-44`, manifest `AndroidManifest.xml:141-150` |
| Passkey login | `authProvider.passkeyLogin()`; Android native via Credentials API | `login_form.dart:420-440`, `android/.../passkey/PasskeyPlugin.kt:8-17`, `pigeon/passkey_api.dart` |
| Post-login | request gallery permission; if Android "sync remote deletions" on -> MANAGE_MEDIA dialog (Cancel / Settings); kick off sync flow; connect websocket; mark feature message seen; replaceAll TabShell | `login_form.dart:195-275` |
| Version mismatch banner (amber) | warns if app/server versions incompatible | `login_form.dart:84-96,440-470` |
| Footer | `vX.Y.Z` and "Logs" link -> AppLog | `login.page.dart:30-66` |
| Error toasts | handshake exception, API exception, server error, invalid URL | `login_form.dart:138-170` |

### 2.2 Main timeline / Photos tab (`presentation/pages/dev/main_timeline.page.dart`, `presentation/widgets/timeline/*`) A+I
| Feature | Behaviour | Source |
|---|---|---|
| App bar (`ImmichSliverAppBar`, floating) | Immich logo; **cast** button (only while casting); **backup indicator** (opens Backup; shows off/error/uploading/ok badge); **profile avatar** (tap = account dialog; long-press = toggle read-only) | `lib/widgets/common/immich_sliver_app_bar.dart:25-200`, default appBar `timeline.widget.dart:40` |
| Memory lane | horizontal strip of memory cards above the grid (height 200 when memories exist) | `main_timeline.page.dart:42-47`, `presentation/widgets/memory/memory_lane.widget.dart:30,55` |
| Grid | tiles per row (default 4, 2-6), group by day/month, storage indicator badge (cloud-off/etc. - `timelineStorageIndicator` default true), pinch-zoom changes tiles per row (persisted), drag scrubber with date bubble (snap-to-month unless smooth scrubbing; snap needs >=12 months), month/day headers with bulk-select button, scroll-to-top / scroll-to-date events, restore scroll position | `timeline.widget.dart:143-420`, `timeline_pinch_zoom.dart:33,60`, `scrubber.widget.dart`, `header.widget.dart:69-108`, `constants.dart:43`, `timeline.model.dart:1` |
| Multi-select | long-press / drag-select; top bar shows close + count; bottom nav hides; back pops selection | `timeline.widget.dart:229-346`, `multi_select_status_button.widget.dart:13-17`, `timeline_drag_selection.dart`, `timeline_drag_region.dart` |
| Bottom sheet for selection (`GeneralBottomSheet`) | Action column (each hides when not applicable): Troubleshoot, Share, Share link, Download, Delete/Trash, Favorite/Unfavorite, Archive/Unarchive, Add tags, Edit date/time, Edit location, Move to/Remove from locked folder, Stack/Unstack, Delete from device ("free local"), Upload; plus "add to album" (album selector with new-album) | `presentation/widgets/bottom_sheet/general_bottom_sheet.widget.dart:25-92`, `base_bottom_sheet.widget.dart:41-106` |
| Pending uploads banner (albums) | | `presentation/widgets/album/pending_uploads_banner.widget.dart` |

### 2.3 Search tab (`presentation/pages/search/search.page.dart`) A+I
| Feature | Source |
|---|---|
| Text search modes (menu `show_text_search_menu`): **Context** (CLIP smart search, needs `serverFeatures.smartSearch`), **Filename**, **Description**, **OCR** (server >= syncAssetOcrV1 3.0.0) | `search.page.dart:50-53,506-509,536-601`, `server_capability.model.dart:14` |
| Filter chips (bottom sheets): People, Location (country/state/city), Tags, Camera (make/model), Date range (picker with quick date), Media type (any/image/video; `AssetType.other` = any), Star rating, Display options (not in album, archived, favorite) | `search.page.dart:158-489,660-707`; model `lib/models/search/search_filter.model.dart:49-64`; pickers in `lib/widgets/search/search_filter/*` |
| Quick links shown when empty: Recently taken, Recently added, Videos, Favorites | `search.page.dart:894-913` |
| Results: paginated grid (`paginatedSearchProvider`); "no results"/"no more results"; thumbnails open AssetViewer (origin `search`) | `search.page.dart:767-861`, `paginated_search.provider.dart:11-37` |
| "View similar photos" (from viewer) pre-fills filter via `searchPreFilterProvider` and navigates to Search | `presentation/actions/similar_photos.action.dart:19-40` |
| Tag chip in asset details opens Search prefiltered | `asset_details/tag_details.widget.dart:51` |
| Search tab cleared on re-entry | `tab_shell.page.dart:117-119` |

### 2.4 Albums tab (`presentation/pages/album.page.dart`, `presentation/widgets/album/album_selector.widget.dart`) A+I
- App bar "+" -> CreateAlbum (`album.page.dart:48`). Pull-to-refresh (`:23`). Tap album -> RemoteAlbum (`:56`). Scrollbar when >20 albums (`:35`).
- Search field (`search_albums`), quick filter `all / sharedWithMe / myAlbums` (`lib/models/albums/album_search.model.dart:1`; `album_selector.widget.dart:50,93-98,195`).
- Sort menu: title, asset count, last modified, created, most recent, most oldest + reverse toggle (`lib/providers/album/album_sort_by_options.provider.dart:5-27`; persisted `albumSortMode`/`albumIsReverse`, `album_selector.widget.dart:107-108`).
- List/grid toggle persisted as `albumIsGrid` (`album_selector.widget.dart:88-90,201-210`).
- Same selector is reused as "Add to album" picker (viewer/timeline), including new-album modal (`new_album_name_modal.widget.dart`).

### 2.5 Library tab (`presentation/pages/library.page.dart`) A+I
| Tile | Opens | Source |
|---|---|---|
| Favorites | FavoriteRoute | `:59-60` |
| Archived | ArchiveRoute | `:65-66` |
| Shared links | SharedLinkRoute | `:75-76` |
| Trash (only if `serverFeatures.trash`) | TrashRoute | `:43-83` |
| People card | PeopleCollectionRoute | `:164` |
| Places card | PlaceRoute | `:229` |
| On this device card | LocalAlbumsRoute | `:283` |
| Memories card | MemoryListRoute | `:353` |
| Quick-access list: Folders, Locked folder, Partners, then one row per partner sharing with you ("<name>'s photos") | FolderRoute / LockedFolderRoute / PartnerRoute / PartnerDetailRoute | `:429-463` |

### 2.6 Remote album (`presentation/pages/remote_album.page.dart`) A+I
- Timeline of the album with `RemoteAlbumSliverAppBar` (cover, editable title/description, shared-user avatars, chat/activity button) (`:196-232`, `lib/widgets/common/remote_album_sliver_app_bar.dart`).
- Kebab menu (`presentation/widgets/remote_album/album_option.widget.dart:9-125`): Edit album (owner, or editor if server >= 2.6.2 `albumEditorUpdate`), Add photos (owner/editor -> AssetSelectionTimeline), Add users (owner -> UserSelection), Leave album, Change display order, Create shared link, Options (-> AlbumOptions), Delete album (red, confirm dialog `remote_album.page.dart:110-160`). Owner-only gating: `:436-446`.
- Edit dialog: name (required) + description (`:245-376`).
- Slideshow button in app bar (`remote_album_sliver_app_bar.dart:82`).
- Selection bottom sheet (`remote_album_bottom_sheet.widget.dart:83-110`): Troubleshoot, Share, Share link, [owner: Archive, Favorite], Download, [owner: Delete, Edit date/time, Edit location, Lock, Stack], Delete-from-device, [owner: Remove from album, Set as album cover], add to other album.
- **Album options page** (`album_options.page.dart`): owner row, shared users list (tap -> "Remove user" for owner / "Leave album" for self), "Invite people", toggle "Comments and likes" (activity enabled, owner only) (`:34-242`).
- **User selection** (`user_selection.page.dart:47-134`): chips + suggestion list, "Add".
- **Create album** (`create_album.page.dart`): title, description, "Add photos" (AssetSelectionTimeline), "Create" (`:148-266`).
- **Activities** (`activities.page.dart:17-58`): comments list (dismissible own comments), add comment field (`activity_text_field.dart`), like button (`like_activity_action_button.widget.dart`); can be asset-scoped (`assetId`).

### 2.7 Asset viewer (`presentation/widgets/asset_viewer/*`) A+I - see section 3.

### 2.8 Other timeline pages (all `Timeline` + bottom sheet) A+I
| Page | Content | Actions | Source |
|---|---|---|---|
| Favorites | favourites timeline (own) | `FavoriteBottomSheet` (Troubleshoot, Share, Share link, Favorite, Archive, Download, Delete, Edit date, Edit location, Lock, Stack, free-local) | `presentation/pages/favorite.page.dart:25-36`, `favorite_bottom_sheet.widget.dart:75-90` |
| Archive | archived assets | `ArchiveBottomSheet` (same minus Tags; Archive first) | `archive.page.dart`, `archive_bottom_sheet.widget.dart:76-88` |
| Trash | trashed assets; info banner `trash_page_info`; app-bar menu: Empty trash (confirm), Restore all (confirm); selection bar: Troubleshoot, Delete (permanent), Restore | `trash.page.dart:37-146`, `trash_bottom_sheet.widget.dart:22-25` |
| Locked folder | PIN-guarded; locks again on app pause/pop; hides content when app not resumed; sheet: Troubleshoot, Share, Download, Delete, Remove from locked folder | `locked_folder.page.dart:23-79`, `locked_folder_bottom_sheet.widget.dart:19-24` |
| Videos | all videos | `video.page.dart:14-32` |
| Recently added / taken | | `recently_{added,taken}.page.dart` |
| Partner detail | partner's shared timeline; info box with **"show in my timeline" switch** (`inTimeline`); sheet: Troubleshoot, Share, Download, add to album | `partner_detail.page.dart:18-124`, `partner_detail_bottom_sheet.widget.dart:68-71` |
| Local albums ("On this device") | list of device albums with counts; tap -> `LocalTimelineRoute`; sheet: Troubleshoot, Share, Delete, free-local, Upload | `local_album.page.dart:14-82`, `local_album_bottom_sheet.widget.dart:69-74` |
| Folders (server folders) | folder tree browse, sort toggle (`Icons.swap_vert`), tap file -> AssetViewer | `pages/library/folder/folder.page.dart:86-215` |
| Places | search "filter places", map header (-> MapRoute), city tiles -> PlaceDetail timeline | `place.page.dart:65-166`, `place_detail.page.dart` |
| People collection | search/filter, grid of people; tap -> Person; "add a name" | `people_collection.page.dart:37-114` |
| Person | `PersonSliverAppBar`; kebab -> Edit name, Add/Edit birthday | `person.page.dart:40-100`, `person_option_sheet.widget.dart:22-28`, `person_edit_name_modal`, `person_edit_birthday_modal` |
| Memories list | grid of memories, favourite icons | `memory_list.page.dart:33-58` |
| Memory viewer | full-screen story: horizontal pages per memory, tap left/right = prev/next asset, progress segments, epilogue, close button, video indicator; opens from lane/list/deep link | `memory.page.dart:39-366` |
| Map | MapLibre map with asset markers (GeoJSON source reloaded on camera move, no clustering), `my_location` button (geolocator permission), back button, settings (more_vert) -> bottom sheet; draggable bottom sheet shows timeline of assets in visible bounds + count | `map.page.dart:20-67`, `presentation/widgets/map/map.widget.dart:28-283`, `map_settings_sheet.dart:46-104`, `bottom_sheet/map_bottom_sheet.widget.dart:17-110` |
| Map location picker | pick lat/lng for "edit location"; "use location" and "my location" | `pages/search/map/map_location_picker.page.dart:109-152` |
| Asset selection timeline | picker timeline for create-album/add-photos; locks already-selected assets; returns Set | `asset_selection_timeline.page.dart` |
| Shared links list | list of links (expiry chip, upload/download/metadata chips, copy, edit, delete), empty state | `pages/library/shared_link/shared_link.page.dart:37-71`, `widgets/shared_link/shared_link_item.dart:29-206` |
| Shared link create/edit | album/individual; description, password, custom URL slug, show metadata, allow download, allow upload, expire after (never/30 min/1 h/6 h/1 d/7 d/30 d/3 months/1 year presets, `shared_link_edit.page.dart:37-47`, + custom date-time), create/copy/share/Done, delete | `shared_link_edit.page.dart:38-514` |
| Partners | list of users you share with, add (dialog of eligible users), remove (confirm "stop photo sharing") | `pages/library/partner/partner.page.dart:33-92`, `presentation/actions/partner.action.dart:12-126` |
| Slideshow | full-screen auto-advance (look/duration/direction/repeat from settings), play/pause, settings gear (-> Settings > viewer), wakelock, immersive UI, tap toggles bar | `slideshow.page.dart:52-311`, `presentation/widgets/slideshow/*` |
| Edit image | crop (aspect: free/original/preset ratios), rotate left/right, flip horizontal/vertical, reset, save (`applyEdits`, waits for `AssetEditReadyV1/V2` websocket event up to 10 s), discard-confirm | `edit/edit.page.dart:22-346`, `presentation/actions/edit_asset.action.dart:22-83`; needs server >= 2.6.0 (`syncAssetEditsV1`) |
| Profile picture crop | crop then upload as profile picture | `profile/profile_picture_crop.page.dart:96-148` |
| Download info | list of in-progress downloads, "Clear all" | `download_info.page.dart:24-49` |
| Troubleshoot | debug info for local/remote asset matching (checksum etc.) | `asset_troubleshoot.page.dart:21-359` |
| What's new | list of `FeatureHighlight` cards (`whats_new.page.dart:16-30`) | `whats_new.page.dart:16`, `feature_message/*` |
| Cleanup preview | grid of assets that "Free up space" would remove | `cleanup_preview.page.dart:22` |

### 2.9 Account dialog (profile avatar tap) A+I (`lib/widgets/common/app_bar_dialog/*`)
Close; profile info (name/email, tap avatar = pick image via `image_picker` max 1024px, upload as profile picture - `app_bar_profile_info.dart:45-81`); server update notification (open Play Store/release link, `server_update_notification.dart:39-80`); Settings; Free up space (-> SettingsSub freeUpSpace); App logs; Sign out (confirm); server storage usage; links Documentation (`docs.immich.app`), GitHub, Licenses (`app_bar_dialog.dart:90-226`); server info box (app version, server version, server URL, latest version) (`app_bar_server_info.dart:49-62`); read-only banner (`:232-250`).

## 3. Asset viewer

Route `AssetViewerRoute` (fade-in, non-opaque) `router.dart:151-163`. PageView over timeline service; zoomable (photo_view fork `lib/widgets/photo_view`); drag-down dismiss with scale/opacity; drag-up opens details sheet; tap toggles controls, or (if `viewerTapToNavigate`) tap left/right quarter = prev/next; long-press plays motion-photo video; preloads neighbours; native video player; stack row for stacked assets (hidden in trash); OCR overlay; casting hand-off on page change (`asset_viewer.page.dart:162-215,295-337`, `asset_page.widget.dart:140-330`).

| UI zone | Items | Visibility rule | Source |
|---|---|---|---|
| Top bar | Back; date + time title; [motion-photo toggle]; [chat icon if album shared+activity enabled]; Favorite icon (owner); kebab. Locked view: kebab only. Hidden in read-only | | `viewer_top_app_bar.widget.dart:50-109` |
| Bottom bar | Restore (trash, owner), Share, then (not locked, not trash) Upload (local-only), Edit (owner, editable image, server>=2.6.0), **Add** menu (remote assets: "Add to album", and for owner "Archive/Unarchive", "Move to locked folder"), Delete/Trash; OCR toggle for images | | `bottom_bar.widget.dart:47-96`, `add_action_button.widget.dart:25-135` |
| Kebab menu (everything not in bottom bar, in groups) | Info; Share link; Cast; Set album cover; View similar photos; Set as profile picture; View in timeline; Slideshow; Download (remote, not local); Open in browser; Unstack; Remove from album; Delete from device (merged asset); Like (activity); Troubleshoot (advanced) | per `ActionButtonType.shouldShow` | `lib/utils/action_button.utils.dart:60-246`, `viewer_kebab_menu.widget.dart:22-82` |
| Details sheet (swipe up / Info) | date-time (+edit), owner ("shared by"), description (editable), people (tap -> Person, add name), location (+edit, OSM map, tap opens openstreetmap.org via `launchUrl`), technical details (camera/lens/exposure/file), rating (stars, server-synced), "Appears in" albums, tags (add/remove/view all -> Search) | | `asset_details.widget.dart:43-57`, `asset_details/*.dart` |
| Action semantics | Delete: trash if server trash feature on and not already trashed/locked, else permanent with confirm; local+remote handled (Android shows device-trash/delete system prompt); Undo toast on trash/archive/unlock. Lock: confirm if local copy exists then deletes local copy. Archive/Favorite/Lock/Stack/Tag etc. act via `assetService.update` | | `presentation/actions/delete.action.dart:21-165,240-273`, `lock.action.dart:51-105`, `archive.action.dart:44-66`, `favorite.action.dart:40-61` |
| Share | dialog "original vs preview" (default from setting `shareFileType`, default original); prepares file, `share_plus` | | `share.action.dart:21-164`, `share_config.dart:9` |
| Download | background_downloader groups image/video/livephoto; notifications; then re-sync local + hash | | `download.action.dart:19-49`, `lib/utils/bootstrap.dart:16-45`, `constants.dart:21-24` |
| Open in browser | `<server>/photos/<id>` (or `/favorites`, `/trash`, `/archive` prefixes) | | `open_in_browser.action.dart:15-35` |
| Floating download button | shows active downloads -> DownloadInfo | | `download_status_floating_button.widget.dart` |

Other multi-asset actions (timeline selection only): Edit date/time (`edit_datetime.action.dart:26-99`), Edit location (`edit_location.action.dart:26-84`, uses MapLocationPicker), Tag (`tag.action.dart:24-111`), Stack/Unstack (needs >=2 to stack; `stack.action.dart:13-72`), Cleanup-local "Delete from device" for backed-up assets (`delete.action.dart:166-205`), Remove from album (`remove_from_album.action.dart`), Set album cover (single), Restore (`restore.action.dart`), Upload with progress dialog (`upload.action.dart:15-145`).

## 4. Settings

Entry: `SettingsRoute` -> list of `SettingSection` (order): Advanced, Asset viewer, Backup, Free up space, Language, Networking, Notifications, Passkeys (only if logged in AND server passkey-enabled), Preferences, Timeline ("asset list"), Sync status, then "What's new" (`lib/pages/common/settings.page.dart:23-135`). Tablet layout = master/detail (`:139-179`). Sub-pages = `SettingsSubRoute(section)` (`:181-194`).

Key naming: `SettingsKey.x` (Drift `settings` table; stored only when != default) vs `StoreKey.x` (id in store table).

### 4.1 Preferences (`widgets/settings/preference_settings/*`) A+I
| Option | Key | Default | Notes | Source |
|---|---|---|---|---|
| Theme: follow system / dark | `themeMode` (ThemeMode) | system | system switch + dark switch | `theme_setting.dart:17-76`, `theme_config.dart:11` |
| Colourful interface | `themeColorfulInterface` | true | tints surfaces | `theme_setting.dart:47,69`, `theme_config.dart:14` |
| Primary colour | `themePrimaryColor` (indigo, deepPurple, pink, red, orange, yellow, lime, green, cyan, slateGray) | indigo | | `primary_color_setting.dart:40,100`, `lib/constants/colors.dart:3`, `theme_config.dart:12` |
| Dynamic (system/Material-You) colour | `themeDynamic` | false | **Android 12+** wallpaper palette (`DynamicTheme.fetchSystemPalette`, `main.dart:94`); shown as "system primary colour" tile | `primary_color_setting.dart:35,113`, `theme_config.dart:13` |
| Haptic feedback | `StoreKey.enableHapticFeedback` (126) via `AppSettingsEnum` | true | | `haptic_setting.dart:23-26`, `app_settings.service.dart:7` |
| Default share quality (original/preview) | `shareFileType` | original | | `share_setting.dart:23-41`, `share_config.dart:9` |

### 4.2 Asset viewer (`asset_viewer_settings/*`) A+I
| Option | Key | Default | Source |
|---|---|---|---|
| Load original image (instead of preview) | `imageLoadOriginal` | false | `image_viewer_quality_setting.dart:18-32`, `image_config.dart:8` |
| Tap left/right edges to navigate | `viewerTapToNavigate` | false | `image_viewer_tap_to_navigate_setting.dart:17-27`, `viewer_config.dart:12` |
| Auto-play video | `viewerAutoPlayVideo` | true | `video_viewer_settings.dart:21`, `viewer_config.dart:11` |
| Loop video | `viewerLoopVideo` | true | `:24`, `viewer_config.dart:9` |
| Load original video | `viewerLoadOriginalVideo` | false | `:27`, `viewer_config.dart:10` |
| Slideshow: repeat | `slideshowRepeat` | true | `slideshow_settings.dart:23-42`, `slideshow_config.dart:10` |
| Slideshow: duration (s) | `slideshowDuration` | 5 | `:26,46`, `slideshow_config.dart:11` |
| Slideshow: look (contain / cover / blurredBackground) | `slideshowLook` | blurredBackground | `:29,53-59`, `slideshow_config.dart:12` |
| Slideshow: direction (forward / backward / shuffle) | `slideshowDirection` | forward | `:32,70-78`, `slideshow_config.dart:13` |

### 4.3 Timeline / "Asset list" (`asset_list_settings/*`) A+I
| Option | Key | Default | Source |
|---|---|---|---|
| Tiles per row (slider 2-6) | `timelineTilesPerRow` | 4 | `asset_list_layout_settings.dart:18-27`, `timeline_config.dart:10` |
| Group by (day / month) (enum also has auto, none - auto falls back to day) | `timelineGroupAssetsBy` | day | `asset_list_group_settings.dart:21-43`, `timeline_config.dart:11`, `timeline.service.dart:47-51` |
| Show storage indicator | `timelineStorageIndicator` | true | `asset_list_settings.dart:24-26`, `timeline_config.dart:12` |
| Smooth scrubbing (disables month snapping) | `timelineSmoothScrubbing` | false | `:33-36`, `timeline_config.dart:13`, `timeline.widget.dart:331-332` |

### 4.4 Backup (`backup_settings/backup_settings.dart` + Backup page) 
| Option | Key | Default | Plat | Source |
|---|---|---|---|---|
| Use cellular for videos | `backupUseCellularForVideos` | false | A+I | `backup_settings.dart:190-193`, `backup_config.dart:10` |
| Use cellular for photos | `backupUseCellularForPhotos` | false | A+I | `:204-207`, `backup_config.dart:11` |
| Only when charging | `backupRequireCharging` | false | A | `:26-36,219-222`, `backup_config.dart:12` |
| Trigger delay (slider 5 s / 30 s / 2 min / 10 min) | `backupTriggerDelay` (seconds) | 30 | A | `:230-252,264-274`, `backup_config.dart:13` |
| Sync albums (create/keep server albums from linked device albums) + "Organize into albums" manual sync button | `backupSyncAlbums` | false | A+I | `:90-135`, `backup_config.dart:14` |
| Backup enabled (toggle on Backup page) | `backupEnabled` | false | A+I | `backup_config.dart:9`, `backup_toggle_button.widget.dart:8-52` |
| Android native: WorkManager observer (content-URI trigger on MediaStore images/video, delay=trigger delay, max delay x10, charging constraint), 1 h periodic worker (15 min flex), retry worker (battery not low, exponential 1 min), foreground notification channel `immich::background_worker::notif` (id 100) | | A | `android/.../background/BackgroundWorkerApiImpl.kt:53-113`, `BackgroundWorker.kt:61-160`, `BackgroundWorkerPreferences.kt:9-19` |

Backup page (`pages/backup/backup.page.dart`): header with back and gear (Backup options); sync-failed warning; notification permission prompt (`:212-221`); background battery-optimisation info dialog (`:240-251`); "Notification / battery optimisation reliability" tile (`:274-297`); upload details link (`:306`); selected/excluded albums summary (all / none) + "Select" -> BackupAlbumSelection (`:322-410`); total / backed-up / remainder cards (`:425-530`); backup toggle; Backup album selection: search, select all/deselect all, tri-state (include/exclude) per album, info about assets scattered across albums, creating linked albums progress (`backup_album_selection.page.dart:152-497`); Backup options page (network requirements etc.) (`backup_options.page.dart:22-72`); Upload detail page lists uploading/errored items with details dialog (`upload_detail.page.dart:83-617`); Backup asset detail = remainder list with "view in timeline" (`backup_asset_detail.page.dart:24-94`).
Upload engine: `background_downloader` upload groups `manual_upload_group` / `backup_group` / `backup_live_photo_group` (`constants.dart:18-20`); notifications "Uploading media / Upload finished" (`bootstrap.dart:33-44`); iOS live-photo two-step upload I-only (`background_upload.service.dart:221-310`). Foreground upload service for share-intent/manual uploads (`lib/services/foreground_upload.service.dart`).

### 4.5 Free up space (`free_up_space_settings.dart`, `lib/services/cleanup.service.dart`) A+I (Android device-trash prompts A-only)
Wizard: step 1 choose cutoff date (cutoff day/year chips, custom date) and what to keep (favourites `cleanupKeepFavorites` default true; always keep photos/videos `cleanupKeepMediaType` none|photosOnly|videosOnly; keep albums `cleanupKeepAlbumIds`; `cleanupCutoffDaysAgo` default -1; `cleanupDefaultsInitialized`) -> Continue; step 2 Scan (found N assets + size; iCloud shared albums excluded note [iOS]; Preview -> CleanupPreview; Rescan); step 3 Delete (confirm dialog; on Android assets go to device trash "move_to_device_trash"; success summary). Source: `free_up_space_settings.dart:179-875`, `cleanup_config.dart:9-13`, `delete.action.dart:240-273`.

### 4.6 Networking (`networking_settings/*`) A+I (Wi-Fi SSID/background-location details are Android-specific permissions)
| Option | Key | Default | Source |
|---|---|---|---|
| Automatic endpoint switching | `networkAutoEndpointSwitching` | false | `networking_settings.dart:24,137`, `network_config.dart:11` |
| Local network: Wi-Fi name (SSID) + local server URL; "use current connection" button | `networkPreferredWifiName`, `networkLocalEndpoint` | null | `local_network_preference.dart:49-209`, `settings_key.dart:31-32` |
| External network: ordered/drag-reorderable list of endpoint URLs (validated, add/delete) | `networkExternalEndpointList` | [] | `external_network_preference.dart:32-137`, `endpoint_input.dart:81-109` |
| Current server address (+ http/https icon, active marker) | read-only | | `networking_settings.dart:108-122` |
| Location permission prompts (needed to read SSID; "Always" for background) | | | `networking_settings.dart:40-71`, `network.provider.dart` (`requestWifiReadBackgroundPermission`) |
| Logic | Wi-Fi name == saved SSID -> use local endpoint; else try external endpoints in order (first reachable wins; each validated via ping) | | `lib/services/auth.service.dart:141-200` |
Permissions in manifest: `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`, `ACCESS_WIFI_STATE`, `ACCESS_NETWORK_STATE`, FGS_LOCATION (`AndroidManifest.xml:15-26`).

### 4.7 Advanced (`advanced_settings.dart`) A+I unless noted
| Option | Key | Default | Source |
|---|---|---|---|
| Troubleshooting (enables "Troubleshoot" action) | `StoreKey.advancedTroubleshooting` (114) | false | `advanced_settings.dart:~30,71`, `app_settings.service.dart:5`, `setting.model.dart:4` |
| **Sync remote deletions** (MANAGE_MEDIA; SDK >= 31) | `StoreKey.manageLocalMediaAndroid` (137) | false | **A** `advanced_settings.dart:57-93` (`sdkInt >= 31`) |
| "Manage media access" row: allowed/not allowed, tap -> system permission | | | **A** `:91-103` |
| Log level slider (levels 1-8) | `SettingsKey.logLevel` | info | `:105`, `app_config.dart:33` |
| Prefer remote image (instead of local files) | `imagePreferRemote` | false | `:36,114`, `image_config.dart:8` |
| Custom proxy headers -> HeaderSettings page (add/delete name/value; stored `networkCustomHeaders`) | | {} | `custom_proxy_headers_settings.dart:17-24`, `headers_settings.page.dart:57-161`, `network_config.dart:15` |
| SSL client certificate: import PKCS12 (+password prompt) / remove | native `NetworkApi.addCertificate/removeCertificate/hasCertificate` | | `ssl_client_cert_settings.dart:48-88`, `pigeon/network_api.dart:34-42`, Android `core/NetworkApiPlugin.kt`, `HttpClientManager.kt` |
| Read-only mode | `StoreKey.readonlyModeEnabled` (138) | false | `:121-130` |
| Clear image cache (shows MiB freed) | native `remoteImageApi.clearCache()` | | `:138-171` |

### 4.8 Language (`language_settings.dart`) A+I
Searchable list of `locales` (constants/locales.dart, ~60 entries), "Apply" (EasyLocalization); default system locale (`lib/services/localization.service.dart`, `lib/providers/locale_provider.dart`).

### 4.9 Notifications (`notification_setting.dart`) A+I
Shows whether OS notification permission granted; button requests (`Permission.notification`) or opens system settings (`notification_setting.dart:44-60`, `providers/permission.provider.dart:20-27`). Manifest `POST_NOTIFICATIONS` (`AndroidManifest.xml:14`). No push/FCM client is wired (only a `default_notification_icon` meta-data, `:42-44`); notifications are local: download/upload progress (background_downloader), Android background-worker foreground notification (`BackgroundWorker.kt:138-160`).

### 4.10 Passkeys (`passkey_settings.dart`) A+I (Android via Credentials API)
Lists server passkeys (name, created, last used); New passkey, Rename, Delete (confirm) (`passkey_settings.dart:17-58`, `presentation/actions/passkey.action.dart:12-134`).

### 4.11 Sync status (`pages/settings/sync_status.page.dart` -> `widgets/settings/beta_sync_settings/sync_status_and_actions.dart`) A+I
Jobs: Sync local, Sync remote, Hash assets (tap to run); Actions: Clear file cache, Export database, Reset SQLite (confirm; clears Store and goes to Login); counts for local/remote assets, albums, memories, hashed assets, trash (`:113-407`).

### 4.12 Logs
`AppLogPage` (list, delete, share; detail with copy) `pages/common/app_log.page.dart:55-99`, `app_log_detail.page.dart:47-109`.

### 4.13 Map settings (inside Map sheet) A+I
`mapThemeMode` (system/dark; default system), `mapShowFavoriteOnly` false, `mapIncludeArchived` false, `mapWithPartners` false, `mapRelativeDate` (dropdown: 0=all, 1 day, 7 d, 30 d, plus time-relative entries; `map_settings_time_dropdown.dart:32-43`), `mapCustomFrom`/`mapCustomTo` (custom date range) - `map_settings_sheet.dart:46-104`, `map.state.dart:70-95`, `map_config.dart:12-16`.

### 4.14 Other persisted settings
`albumSortMode` (mostRecent) / `albumIsReverse` (true) / `albumIsGrid` (false) (`album_config.dart:10-12`); `featureMessageSeenRelease` (0.0.0) (`feature_message_config.dart:9`); `StoreKey` values: version, currentUser, deviceId, serverUrl, accessToken, serverEndpoint, syncMigrationStatus (`store.model.dart:9-22`).

## 5. Authentication & security

| Feature | How | Source | Plat |
|---|---|---|---|
| Email+password | `authService.login` | `auth.service.dart:82`, `login_form.dart:287` | A+I |
| OAuth (PKCE, in-app custom tab) | callback scheme `app.immich` path `/oauth-callback`; Android `CallbackActivity` | `oauth.service.dart:6-44`, `AndroidManifest.xml:141-150` | A+I |
| Passkey sign-in + management | server-side WebAuthn; Android Credentials API (`androidx.credentials`) | `PasskeyPlugin.kt:8-17`, `android/app/build.gradle:99-100`, `pigeon/passkey_api.dart` | A+I |
| Change password | forced after admin reset | `change_password_form.dart:33-151` | A+I |
| Locked folder PIN | 6-digit PIN (`pinput`), create via `PinRegistrationForm` (confirm), verify via `PinVerificationForm`; server `getAuthStatus` -> `pinCode`, `isElevated`; `unlockAuthSession`; locks again on pause/pop | `routing/locked_guard.dart:25-75`, `pin_registration_form.dart:21`, `pin_input.dart:8-33`, `locked_folder.page.dart:36-49` | A+I |
| Biometric unlock | optional: after PIN verification offer "enable biometric"; PIN stored in secure storage key `secured_pin_code`; `local_auth` prompt; `USE_BIOMETRIC` | `pin_auth.page.dart:25-113`, `constants.dart:15`, `local_auth.service.dart:16`, `AndroidManifest.xml:21` | A+I |
| Custom headers / mTLS | see 4.7 | | A+I |
| Cleartext + user CAs allowed | `usesCleartextTraffic=true`, network security config trusts system+user certs | `AndroidManifest.xml:28-31`, `res/xml/network_security_config.xml:1-9` | A |
| Sign out | confirm, `logout()` (server call, clearLocalData, clears widget credentials), Login | `app_bar_dialog.dart:114-147`, `lib/providers/auth.provider.dart:102,144` | A+I |

## 6. Multi-server / endpoint handling
Single server per install (no account switcher): `serverUrl`/`serverEndpoint`/`accessToken` in Store (`store.model.dart:12-14`). "Multi-endpoint" = one server reachable at several URLs: local-Wi-Fi URL + ordered external URLs + auto-switching (section 4.6, `auth.service.dart:141-200`; `pigeon/network_api.dart:46` pushes headers/server URLs/token to native image/video clients). Login shows resolved endpoint; `/api` suffix auto-handled.

## 7. Onboarding / permissions
No onboarding route. Permission points:
- Gallery/media permission requested right after first login (`login_form.dart:262-263`, `providers/gallery_permission.provider.dart:22`). Manifest: READ_MEDIA_IMAGES/VIDEO/AUDIO, READ_MEDIA_VISUAL_USER_SELECTED (partial access), READ/WRITE_EXTERNAL_STORAGE <=32, ACCESS_MEDIA_LOCATION (`AndroidManifest.xml:5-18`); `DevicePermissionStatus` incl. `limited` (`enums.dart:28-37`).
- MANAGE_MEDIA ("sync remote deletions", silent trash/delete) dialog at login (`login_form.dart:209-260`) and Advanced settings (A only; needs SDK 31).
- Notification permission (Backup page prompt, Notifications setting).
- Location (SSID) + background location (Networking), plus current location on map (geolocator).
- Battery optimisation guidance on Backup page.
- Biometric.

## 8. Intents, deep links, widgets, share

| Feature | Detail | Source | Plat |
|---|---|---|---|
| Share-to-Immich (upload) | `SEND` / `SEND_MULTIPLE` for `image/*` and `video/*` (label "Upload to Immich") -> `ShareIntentPage` lists attachments (thumb/icons), "Upload" button, per-file status (not selected/enqueued/uploading/completed/failed) via foreground upload service; handled via `share_handler` | `AndroidManifest.xml:67-90`, `lib/providers/asset_viewer/share_intent_upload.provider.dart:11-73`, `pages/share_intent/share_intent.page.dart:61-212`, `lib/services/share_intent_service.dart:9-11` | A (iOS has own share extension - I) |
| "View in Immich" (open-with) | `VIEW` `content://` for `image/*`, `video/*`; native plugin resolves MediaStore local id (or copies to temp file), Flutter defers until authenticated, resolves/creates transient local asset and opens AssetViewer (video starts with controls hidden); temp file cleanup | `AndroidManifest.xml:93-104`, `android/.../viewintent/ViewIntentPlugin.kt:61-201`, `lib/providers/view_intent/view_intent_handler_android.dart:20-104`, `lib/services/view_intent_asset_resolver.service.dart:34-56`, `lib/services/view_intent.service.dart:19-40`, `pigeon/view_intent_api.dart` | A |
| Custom scheme `immich://` | `memory[?id]`, `asset?id`, `album?id`, `people?id`, `activity?albumId` | `deep_link.service.dart:44-57`, manifest `:107-112` | A+I |
| `https://my.immich.app` links (autoVerify) | paths `/`, `/albums/<uuid>`, `/people/<uuid>`, `/memory`, `/photos/<uuid>` (also `/albums/<id>/photos/<id>` -> viewer with album context) | `deep_link.service.dart:59-84`, manifest `:114-137`, `main.dart:193-232` | A (+I via associated domains) |
| Home-screen widgets (Glance/Compose, Android 8+) | **Random** (config activity: album dropdown None/Favorites/albums + "Show album name" switch; reconfigurable; falls back to random if album empty) and **Memories** (random asset from today's memories, subtitle "N years ago", fallback random). 110x110dp resizable, 20-min WorkManager periodic refresh + single-shot when app triggers (`HomeWidget`), 20-min `updatePeriodMillis=1200000`; tap opens `immich://asset?id=`; logged-out state "Log in to your Immich server"; credentials pushed by `WidgetService` (`widget_server_url`, `widget_auth_token`, `widget_custom_headers`) on login, cleared on logout | `AndroidManifest.xml:156-188`, `res/xml/random_widget.xml`, `memory_widget.xml`, `android/.../widget/{PhotoWidget,RandomReceiver,MemoryReceiver,ImageDownloadWorker,ImmichAPI}.kt`, `widget/configure/RandomConfigure.kt:65-210`, `lib/services/widget.service.dart:14-39`, `lib/constants/constants.dart:31-41` | A (iOS has WidgetKit twins - I) |
| `geo:` / `https` queries (open external maps/browser) | `AndroidManifest.xml:192-201` | A |

## 9. Casting (`lib/providers/cast.provider.dart`, `lib/services/gcast.service.dart`, `lib/repositories/gcast.repository.dart`, `lib/widgets/asset_viewer/cast_dialog.dart`) A+I
Google Cast only (receiver app id `CC1AD845` `gcast.repository.dart:36`); discovery 3 s timeout; dialog lists connected/discovered devices, connect, "stop casting", close (`cast_dialog.dart:26-121`); loads remote assets only (creates a session key token via sessions API, adds `sessionKey` to URL, refreshes before expiry) (`gcast.service.dart:122-156`); viewer kebab "Cast" (`cast.action.dart:10-23`), app bar cast icon while casting (`immich_sliver_app_bar.dart:71-75`); local-only assets show error `local_asset_cast_failed` (`asset_viewer.page.dart:191-212`); video controls sync (current time/duration/play/pause) via `CastState`.

## 10. Realtime / notifications / background (Android)
- Websocket (socket.io) events handled: `AssetUploadReadyV1/V2`, `AssetEditReadyV1/V2`, `on_album_update`, `on_asset_stack_update`, `on_asset_delete`, `on_asset_trash`, `on_asset_restore`, `on_asset_hidden`, `on_asset_update`, `on_config_update`, `on_new_release` (`lib/providers/websocket.provider.dart:90-102`).
- Sync engine: `NativeSyncApi` (Android MediaStore: media changes, hashing with batch limit 512, trash, cloud ids) `pigeon/native_sync_api.dart:119-158`, `android/.../sync/MessagesImpl{26,30,Base}.kt`, `MediaTrashDelegate.kt`; remote sync v2 (`kSyncEventBatchSize=5000`, `constants.dart:9`).
- Foreground-service types: dataSync|shortService (`AndroidManifest.xml:35-40`); FGS_DATA_SYNC, FGS_LOCATION perms.
- Native image pipeline: Glide module, ThumbHash, RAW orientation, `LocalImagesImpl`, `RemoteImagesImpl` (cronet/okhttp) (`android/.../images/*`, `AppGlideModule.kt`).
- Server-sent update notice in profile dialog (version check, `on_new_release`).

## 11. Server capability gates (min server versions)
syncV2 3.0.0; syncAssetOcrV1 3.0.0; syncAssetEditsV1 (edit feature) 2.6.0; syncAssetFacesV2 2.6.0 / V3 3.3.0; syncAuthUsersV2 3.3.0; syncMemoriesV2 3.3.0; albumEditorUpdate 2.6.2; cloudIdMetadata 2.4.0; bulkCloudIdMetadata 2.5.0 (`server_capability.model.dart:5-20`). Server feature flags used: `trash` (Library tile, delete semantics), `smartSearch`.

## 12. Parity checklist for an Android re-implementation (derived)
Must-haves seen above: 4-tab shell; local+remote merged timeline with native MediaStore sync/hash and upload (WorkManager observer + periodic + FGS); viewer with all actions in 3; albums (+shared, roles, activity, links); partners incl. inTimeline; people/places/map/memories/folders/locked folder/trash/archive/favorites; search (4 text modes + 8 filters); free-up-space; settings in section 4; auth (password/OAuth/passkey/PIN/biometric); endpoint switching, custom headers, mTLS; share-intent upload; VIEW intent; deep links (2 hosts); 2 widgets; Google Cast; read-only mode; i18n (`i18n/en.json`, 2436 lines).
