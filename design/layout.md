# Immich²: layout of Restore from Server (mockup)

dunkelherzmann's rule (2026-12-06): "No☰, immich2 should be an immich clone + server to phone sync, keep original ui and
original wording". So the rest of the app is upstream's v3.4.2 layout, unchanged (`SPECIFICATION.md` §1), and Server →
phone is built only from upstream's own widgets, icons and strings. There is no ☰, no ⋮ of our own and no house style.

Mockup: `server-to-phone-<state>-<light|dark>.png` (412×915 dp at 2x), all states side by side in
`server-to-phone-overview-<light|dark>.png`. Source: `server-to-phone-mockup.py`, rendered by
`render-server-to-phone.sh`. Upstream source for each part: `references.md`. Measurements come from upstream's source
and the study's runtime pictures (`.investigation/runtime/*.png`); where they disagree the runtime wins (surface
#FBF8FF, 4 tiles per row).

## Where it is (frames 1, 2)

- **Settings**: a `SettingsCard` "Restore from Server" with the subtitle "Download what's only on the server", right after
  Free Up Space, icon `cloud_download_outlined`.
- **Account dialog**: a row "Restore from Server" right after Free Up Space, same icon, in the dialog's own row style.
- Nothing else changes on upstream's screens: no Backup-page card.

## The page (frames 3–5, 11–14): a Settings sub-page laid out like Free Up Space

1. **App bar**: back arrow and "Restore from Server", title on the left (`centerTitle: false`, as settings sub-pages).
2. **Intro box** (Free Up Space's: surfaceContainerLow, radius 12, primary border at 0.25): the description, which
   also says where downloads go (DCIM, a folder per server album).
3. **Stepper** with two steps, styled as Free Up Space's (complete = primary circle with ✓, current = onSurface 0.6,
   disabled = 0.38):
   - **Scan** [`scan`]. Its content: four one-line notes as plain text (the first scan fingerprints the whole phone;
     what is not included; an item in several albums is saved once; SD card and cloud-only items), the switch tile
     "Include archived" [`include_archived`], and the full-width **Scan** button with the search icon. While scanning
     (frame 4) the subtitle reads "Scanning" [`scanning`] and, as Free Up Space does, a 28 dp spinner takes the
     button's place, with one progress line under it and a **Cancel** [`cancel`] text button. After a scan the
     subtitle is the result line in primary, "Found 134 assets (2.3 GB)", or "Found 0 assets" in grey.
   - **Download** [`download`]. Its content: "Open the list, select the photos and videos you want and tap Download."
     and the outlined **Preview** [`preview`] button (Free Up Space's, `Icons.preview`). Warnings go above it in Free
     Up Space's orange box (frame 13). Tapping the Scan step opens it again to rescan.
   - **Nothing missing** (frame 11), as Free Up Space: the Scan step stays open with **Rescan** [`rescan`] and the
     orange box "No assets to show" [`no_assets_to_show`] under it; Download stays disabled.
4. **Errors on the page**: server unreachable shows the error `ImmichToast` and the button reads **Retry** [`retry`]
   (frame 14); the last result stays saved, hidden (step 1 grey, no result line, Download disabled), and shows again once a scan works. With "selected photos only" access the orange box explains it and
   the button is **Grant permission** [`grant_permission`] (frame 12). With no photo access at all, upstream's own
   behaviour (it asks after login; upstream has no permission page).

## The list (frames 6–10, 15): the Preview page, like upstream's CleanupPreview

- App bar centred: "Not on this phone (134)" (CleanupPreview's "Assets to remove ({count})" pattern).
- Upstream's `Timeline`: month headers (24), day headers (15) each with the check-circle button on the right, 4 tiles
  per row, 2 dp gaps, the `cloud_outlined` storage badge (server only) on every tile, video length and
  `play_circle_outline` at top right. Tapping a tile opens upstream's viewer.
- **Selecting is upstream's**: long-press a tile, then tap to add or remove; the day header's check-circle selects or
  deselects the whole day (filled `check_circle_rounded` in primary when all of it is selected). Upstream has **no
  "Select all"** on the timeline, so there is none here. Selected tiles: tinted fill, image inset 6, radius 15, ✓ at
  top left. As on upstream's main timeline, the app bar fades out while selecting (the title goes to the Timeline as a
  sliver app bar that fades like `ImmichSliverAppBar`, not to a Scaffold AppBar as in CleanupPreview) and the primary pill at top left shows ✕
  and the count (frame 7).
- **Bottom sheet** (upstream's: surfaceContainer, radius 18, drag handle, at the 0.23 the timeline passes in): one action, **Download** [`download`]
  with `Icons.download`.
- **Downloading** (frame 8): upstream's `DownloadStatusFloatingButton` at the bottom right with the task count; tapping
  it opens upstream's **Download** page (frame 9) with its task tiles ("Downloading", "Download paused", "Waiting to
  retry", "Download failed", "Download complete") and **Clear all** [`clear_all`] at the right of its footer. Upstream's notification
  ("Downloading media", "Download finished") runs meanwhile. A failed item stays in the list, so selecting it and
  tapping Download again is its retry.
- **Done** (frame 10): the success toast "9 downloaded to DCIM, in 3 albums", the button turns into the green
  `download_done`, and the 9 downloaded items leave the list (134 → 125); the one that failed stays listed. When
  nothing is left, the Preview closes and the page shows "No assets to show" (frame 11), the toast still in sight.
- **Not enough space** (frame 15): the error toast; nothing starts and the selection stays.

## Way back for each action that changes data

| Action | Way back |
|---|---|
| Download | ✕ on a task tile stops it; what is already saved stays. The copies are ordinary photos on the phone: upstream's own **Delete from device** [`control_bottom_app_bar_delete_from_local`] on the timeline's sheet, or the phone's gallery, removes them; the server is never touched. |
| Include archived | Switch it back. |
| Scan | Nothing to undo: it only reads the server and the phone and fingerprints photos on the phone. |

## Other points

- **Remembered:** the last result and when it was taken, and Include archived. The selection is not remembered.
- **Leaving:** back clears a selection first, then leaves. A running scan is cancelled on leaving; a running download
  goes on with upstream's notification.
- **Album folders** (spec §3.5): album items go to `DCIM/<album>`, items in no album to `DCIM`; an
  item in several albums is saved once, in its first album.

## Strings

Upstream's own (key): Free Up Space `free_up_space`; Scan `scan`; Rescan `rescan`; Scanning `scanning`; Include archived
`include_archived`; Download `download`; Preview `preview`; Cancel `cancel`; Retry `retry`; Grant permission
`grant_permission`; No assets to show `no_assets_to_show`; Downloading `downloading`; Download paused
`download_paused`; Waiting to retry `download_waiting_to_retry`; Download failed `download_failed`; Download complete
`download_complete`; Download enqueued `download_enqueue`; Clear all `clear_all`; Downloading media
`downloading_media`; Download finished `download_finished`; Delete from device
`control_bottom_app_bar_delete_from_local`; Settings `settings`. The selection count is the bare number in the pill,
as upstream.

New (`immich2_` keys), each with its nearest upstream string:

| New text | Nearest upstream (key: text) |
|---|---|
| Restore from Server | `free_up_space`: Free Up Space |
| Download what's only on the server | `free_up_space_settings_subtitle`: Free up device storage |
| Find the photos and videos on the server that aren't on this phone, and download the ones you choose into DCIM, in a folder for each server album. Your copies on the server stay as they are. | `free_up_space_description`: Move backed-up photos and videos to your device's trash to free up space. Your copies on the server remain safe. |
| The first scan fingerprints every photo on this phone and can take some minutes. | `cleanup_step3_description`: Scan for backed up assets matching your date and keep settings. |
| Not included: trash, locked folder, partners, others' shared albums, external libraries. | `cleanup_icloud_shared_albums_excluded` (iOS note in the same step) |
| A photo in several albums is saved once, in the first one. | none |
| Photos on a missing SD card or only in the cloud are listed as missing. | none |
| Syncing with the server · Reading this phone's gallery · Fingerprinting: {done} of {all} (one centred line at a time under the spinner) | `hashing`: Hashing |
| Found {count} assets ({space}) / Found {count} assets | `cleanup_found_assets_with_size`: Found {count} backed up assets ({size}) |
| Open the list, select the photos and videos you want and tap Download. | `cleanup_step3_description` |
| Not on this phone ({count}) | `cleanup_preview_title`: Assets to remove ({count}) |
| {count} downloaded to DCIM, in {albums} albums | `download_complete`: Download complete |
| Immich² needs access to all photos and videos to compare this phone with the server. With access to selected photos only, it would list photos that are already here. | none (upstream has no permission text) |
| {count} photos on this phone couldn't be read (an SD card or cloud storage), so the list may show some that are already here. | `cleanup_no_assets_found` (same orange box) |
| {count} photos on this phone aren't fingerprinted yet, so the list may show some that are already here. Scan again to finish them. | `cleanup_no_assets_found` |
| Can't reach the server at {address}. Check the connection and try again. | `login_form_server_error`: Could not connect to server |
| Not enough space on this phone: {needed} needed, {free} free. Free some space or choose fewer items. | none |
| No longer on the server | `download_notfound`: Download not found |
| Saved, but the file differs from the server's copy | `download_failed`: Download failed |

## Decided (dunkelherzmann, 2026-12-06)

- No ☰: closed by his words above. Upstream's UI and wording everywhere.
- Server albums recreated under `DCIM/<album>`; no-album items in `DCIM`.

## Album downloads on Android

The three album sketches use sample counts and show the app content without system bars. The app follows Immich's light and dark themes. The original scan and preview frames above still apply to manual downloads.

1. `album-toolbar.png` (A1). On Photos, the server and down arrow opens Restore from Server. Backup and the avatar stay to its right.
2. `album-dashboard.png` (A2–A4). Back returns to the previous screen. Select opens the server album list. The three counts cover unique files across the selection. The example albums share seven files. Automatic downloads start off. Switching them off or removing an album keeps saved photos and videos. Scan opens the existing manual flow.
3. `album-picker.png` (A5). Tap anywhere on a row to change its check mark. Save remembers the selection and returns. Back discards pending changes. To reverse a saved choice, reopen Select and change the check marks.

Allow 48 dp for each tap target and 8 dp between targets. Wrap long names and scroll vertically when text grows. While checking the library, show progress in place of unknown counts. If the check fails, show the cause and Retry. With no selection, prompt for an album before enabling downloads. An empty picker explains that there are no albums.
