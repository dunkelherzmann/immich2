# Immich² specification

I wanted to download photos and videos from my Immich server without changing how I use Immich on Android.
I kept the screens and wording from [Immich v4.0.0](https://github.com/immich-app/immich/tree/v4.0.0)
and put **Restore from Server** next to **Backup** on the Photos toolbar. There's no extra menu.

Use Restore from Server to keep selected albums on your phone or download individual originals.
It uses Immich's own controls and labels wherever they fit. See [the layout](design/layout.md)
and [how downloads work](docs/design/two-way-sync.md).

Immich² also includes three library utilities. Like Immich, it's licensed under AGPL-3.0.

## 1. Everything the official app does

Immich² keeps every feature of the official v4.0.0 Android app, unchanged: logging in to an Immich server (password,
OAuth, passkeys), the timeline, albums, sharing, partners, search, map, memories, people, the locked folder, the
viewer and editor, trash, favourites and archive, the home-screen widgets, local network switching, "Free up space",
and the settings. The full list, with screens, is in [the feature inventory](docs/study/feature-inventory.md).

**Backup and upload are unchanged:** which albums are backed up, background and foreground backup, the Wi-Fi,
cellular and charging rules, and how duplicates are skipped (by checksum) work exactly as in the official app. Restore from Server
(§3) never changes them.

Immich² works with an unmodified Immich server (v3.4.x); it needs nothing on the server side.

## 2. The name: Immich²

- The app calls itself **Immich²** (with a small squared 2) everywhere it shows its own name: the launcher label, the
  window title and the app switcher, the "²" after the Immich wordmark in the app bar, the splash and the login
  screen, the licences page, notifications, the share and "Open with" sheets ("Upload with Immich²", "View in
  Immich²", "Immich² logs"), the home-screen widgets, and the translated text of every language.
- **"Immich" alone means the server or the upstream project** and stays as it is: "Immich server", "Upload to
  Immich", "Buy Immich", "My Immich", the official resources.
- The licences page credits upstream: "Immich² is based on Immich by the Immich team (github.com/immich-app/immich).
  Both are free software under the GNU Affero General Public License v3.0."
- It installs **beside** the official app (its own application ID, `com.dnklhrzmnn.immich2`), with its own
  login, settings and database. Its widgets open Immich² through its own link scheme, `immich2://`; it also answers
  upstream's `immich://` links, so Android may ask which of the two apps should open one. The same holds for the
  OAuth login's return link (`app.immich:///oauth-callback`), which both apps register: with the official app
  installed too, an OAuth login may finish in the wrong app (password login is unaffected).
- The account dialog's "App update is available" (the server is newer than the app) has no Update button: it opened
  the official app's Play Store page, and Immich² has none. "Server update is available" keeps View, which opens
  the Immich server's releases.
- Folder, package and file names use `immich2` (no "²").
- A check (`scripts/immich2_name.py check`, run by `scripts/check.sh`) fails the build's checks when any text the app
  shows still names the app "Immich" alone.

## 3. Restore from Server

The album dashboard follows Backup in reverse. The manual scan follows Free Up Space. There is
no ☰ or ⋮ menu of Immich²'s own. Words in "quotes" below are upstream's own strings where upstream has one (its key in
`i18n/en.json` in brackets); the few new ones, for what upstream has no words for, are marked *new* and go to
`i18n/en.json` under `immich2_` keys, translated into every language upstream translates, in upstream's own terms for
that language (`android/i18n-immich2/`).

### 3.1 Where it is

- **Photos** has a server with a down arrow immediately to the left of Backup. Both buttons stay available.

- **Settings**: a card "Restore from Server" (*new*) with the subtitle "Download what's only on the server" (*new*) and the
  icon `cloud_download_outlined`, right after "Free Up Space" [`free_up_space`].
- **Account dialog** (the avatar in the app bar): a row "Restore from Server" right after "Free Up Space", same icon, in the
  dialog's own row style.

All three open the same dashboard. The gear opens the shared Backup options. The upload switch stays independent.

### 3.2 Backup in reverse

Select server albums by ID and save the selection. Show the selected names, total unique originals, how many are
on the phone and how many remain. Tap Remaining to see the files. Activity opens the transfer history.
The automatic switch starts off. Turning it on copies missing photos and videos to `DCIM` in album
folders. A file in two selected albums needs only one copy. An identical file anywhere in the gallery counts.
Different content with the same name must survive alongside the original.

Check again after successful server refreshes and in Android background work. Android chooses when that runs.
Turning the switch off stops new batches. Queued work can finish. Clearing the selection switches downloads off.
Neither direction propagates deletions. Deselect the album before deleting a local copy you want to keep off
the phone, or the next sync may restore it. Automatic downloads exclude archived files.

#### Manual downloads

A Settings sub-page laid out like Free Up Space's (mockup frames 3–5 and 11–14 in `design/`, layout in
`design/layout.md`):

1. **App bar**: back arrow and "Restore from Server", the title on the left, as upstream's settings sub-pages.
2. **Intro box** (Free Up Space's box) with the description (*new*): "Find the photos and videos on the server that
   aren't on this phone, and download the ones you choose into DCIM, in a folder for each server album. Your
   copies on the server stay as they are." Items in no server album go to `DCIM` itself (§3.5).
3. **A two-step stepper**, styled as Free Up Space's:
   - **Scan** [`scan`]. Its content: four one-line notes (*new*): "The first scan fingerprints every photo on this
     phone and can take some minutes."; "Not included: trash, locked folder, partners, others' shared albums, external
     libraries."; "A photo in several albums is saved once, in the first one."; "Photos on a missing SD card or only in
     the cloud are listed as missing." Then the switch tile "Include archived" [`include_archived`] (off) and the
     full-width **Scan** button. While scanning, the step's subtitle reads "Scanning" [`scanning`] and, as Free Up
     Space does, a spinner takes the button's place with one progress line under it ("Syncing with the server",
     "Reading this phone's gallery", "Fingerprinting: 1,240 of 5,300", *new*) and **Cancel** [`cancel`]. After a scan
     the subtitle is the result: "Found 134 assets (2.3 GB)" (*new*), or "Found 0 assets".
   - **Download** [`download`]. Its content: "Open the list, select the photos and videos you want and tap Download."
     (*new*) and the outlined **Preview** [`preview`] button, which opens the list (§3.4). Warnings (§3.7) show above it
     in Free Up Space's orange box. Tapping the Scan step opens it again to rescan.
   - **Nothing missing**: the Scan step stays open with **Rescan** [`rescan`] and the orange box "No assets to show"
     [`no_assets_to_show`]; the Download step stays disabled.

The page keeps the last result and when it was taken, and the Include archived switch. A running scan is cancelled
when the user leaves the page.

### 3.3 The scan

**Scan** does, in order (each step's line is *new*):

1. Brings the app's copy of the server's library up to date (the same sync the timeline uses).
2. Reads this phone's gallery. This needs access to **all** photos and videos: under Android's "selected photos only"
   access the phone would look emptier than it is and the list would show photos that are already here, so the scan
   doesn't start (§3.7).
3. Fingerprints (SHA-1 checksum) each photo and video on the phone that doesn't have one yet, in **every** album of the
   phone, not only the backed-up ones ("Fingerprinting photos on this phone: 1,240 of 5,300"). The first scan on a full
   phone can take some minutes; later ones only look at new photos. This never adds an album to backup.

**What counts as missing:** a photo or video **of the user's own** on the server whose fingerprint matches **no**
photo or video on the phone. Names are never compared: a renamed copy on the phone counts as present, and two
different photos with the same file name are both listed if only one is on the phone.

**Left out** (said in the notes, §3.2): photos in the server's trash; the locked folder; partners' photos and other
people's photos in shared albums (they are theirs, not the user's library); photos in external libraries (the server
has no fingerprint of their content). Archived photos are left out unless **Include archived** is on.

### 3.4 The list (Preview)

A page like upstream's Free Up Space preview (`CleanupPreview`), titled "Not on this phone (134)" (*new*, after
upstream's "Assets to remove ({count})"):

- Upstream's timeline: month and day headers, newest first, 4 tiles per row, the "on the server only" cloud badge on
  every tile, video length at top right. Tapping a tile opens upstream's viewer (from the server).
- **Selecting is upstream's**: long-press a tile, then tap to add or remove; each **day header's check-circle** selects
  or deselects that day. Upstream's timeline has no "Select all", so there is none here. Nothing is selected when the
  list opens, and the selection is not remembered.
- As on upstream's main timeline, the app bar fades out while selecting (a sliver app bar like `ImmichSliverAppBar`),
  and the pill at the top left shows ✕ and the count.
- Upstream's bottom sheet holds one action: **Download** [`download`].
- Back clears a selection first, then leaves.

### 3.5 Downloading

**Download** saves the chosen items into the phone's gallery, through upstream's own download (the same one as the
viewer's "Download" [`download`]):

- **Where files go.** Each server album has a matching folder on the phone. For example, photos in Travel
  go in `DCIM/Travel/`. Files without an album go directly in `DCIM/`.
  - An item in several server albums is saved **once**, in its first album (the oldest of them, by when it was made on the server),
    with no duplicate copies. The notes (§3.2) say so (*new*): "A photo in several albums is saved once, in the first
    one."
  - Photos already on the phone are never moved or copied into album folders: only downloads land there.
  - Album names that aren't valid folder names are made safe (characters Android refuses, such as `/`, replaced;
    leading dots and trailing spaces removed; an empty result becomes "Album"), and two server albums with the same
    name get a suffix: `Trip`, `Trip (2)`.
- **What:** the original file, byte for byte [`download_original`]. For a photo edited on the server, the original
  (unedited) file is downloaded. A live photo downloads its still and its video.
- **Date:** the copy keeps the photo's taken date, so the phone's gallery sorts it where it belongs.
- **Checked:** each saved file's fingerprint is compared with the server's. A match shows it in the timeline as one
  photo that is both on the server and on the phone, and removes it from the list.
- **Never uploaded again:** the copies match the server's fingerprints, so backup skips them, even when the
  `DCIM` albums are selected for backup.

**Progress** is upstream's own: its download button at the bottom right with the task count opens upstream's
**Download** page, whose task tiles read "Downloading" [`downloading`], "Download paused" [`download_paused`], "Waiting
to retry" [`download_waiting_to_retry`], "Download failed" [`download_failed`] and "Download complete"
[`download_complete`], with **Clear all** [`clear_all`]; upstream's notification ("Downloading media"
[`downloading_media`], "Download finished" [`download_finished`]) runs meanwhile. It goes on with the app in the
background or closed. ✕ on a task tile stops it; what is already saved stays.

**When it's done:** the success toast "9 downloaded to DCIM, in 3 albums" (*new*, "{count} downloaded to
DCIM, in {albums} albums"), and the downloaded items leave the list. An item that **failed stays listed**:
selecting it and tapping Download again is its retry. When nothing is left, the list closes and the page shows
"No assets to show" (frame 11).

**The way back:** the copies are ordinary photos on the phone; upstream's own "Delete from device"
[`control_bottom_app_bar_delete_from_local`] on the timeline, or the phone's gallery, removes them. The server is never
touched.

### 3.6 Choices

Automatic downloads use Backup's cellular options for photos and videos and the existing Android worker.
The manual scan keeps its own Include archived switch. Both paths use the folders in §3.5.

### 3.7 Errors (each names the cause and the next step)

Shown on the page (Free Up Space's orange box or upstream's toast) or on the list, in upstream's words where it has
them; the messages are *new* unless a key is given.

| When | Message | What happens |
|---|---|---|
| Server unreachable during the scan | Error toast "Can't reach the server at <address>. Check the connection and try again." | The button reads **Retry** [`retry`]; the last result stays saved, hidden until a scan works (the Scan step shows as not done, Download disabled). |
| Logged out / session expired | Upstream's own: the app returns to its login page, as anywhere else in the app. | — |
| Only "selected photos" allowed | Orange box: "Immich² needs access to all photos and videos to compare this phone with the server. With access to selected photos only, it would list photos that are already here." | Nothing starts; the button is **Grant permission** [`grant_permission`] (Android asks to allow all). Opening the page with access cut since the last scan shows this box instead of the old result. |
| No photo access at all | Upstream's own behaviour (it asks after login). | — |
| Files the phone lists but can't open (SD card removed, cloud-only files) | Orange box: "12 photos on this phone couldn't be read (an SD card or cloud storage), so the list may show some that are already here." | The result and Preview stay available. |
| Scan cancelled while fingerprinting | Orange box: "4 photos on this phone aren't fingerprinted yet, so the list may show some that are already here. Scan again to finish them." | **Scan** again finishes them. |
| Not enough space | Error toast: "Not enough space on this phone: 310 MB needed, 120 MB free. Free some space or choose fewer items." | Nothing starts; the selection stays. |
| A download fails (network) | Upstream's task tile: "Waiting to retry", then "Download failed" | The item stays listed; selecting it and tapping Download again retries it. |
| Gone from the server meanwhile | "No longer on the server" | Removed from the list. |
| Saved file differs from the server's | "Saved, but the file differs from the server's copy" | The file is kept; the item stays listed. |

### 3.8 Not in this feature

Sync never removes originals on either side. Backup still handles uploads. Partners' photos stay out of scope.

## 4. Platforms

Android 8.0 and later (upstream's minimum, API 26). iOS is not built: Immich² is Android only.

## 5. Build and tests

`CLAUDE.md` has the commands. `scripts/check.sh` runs the name check and upstream's mobile unit tests; Restore from Server
gets its own tests (`docs/design/two-way-sync.md` §7), run on the emulator against a local test server with a test
account and test media.

## Android Utilities

Library opens Utilities with three choices. Each uses the signed-in Immich account inside the app.
Review duplicates lets the user compare a server group and decide which copies to keep. Start with Immich's suggested keeper, using file size and then available EXIF details if the server gives no suggestion.
Deduplicate All uses the recommendations across outstanding groups and moves the other copies to server Trash.
Keep All clears the groups without removing files. Confirm both bulk actions and any move to Trash. Do not merge album memberships.
Review large files orders originals by size and opens the viewer. Manage location lets the user select server assets and apply a location from the map.
No Workflows or download links. See design/utility-layout.md.

### Scan within Review duplicates

A manual read-only scan compares indexed phone photos and videos. Checksum identifies exact copies.
Preview labels visual candidates across formats and resolutions. Compare several frames and duration for local videos.
Offer an explicit option to include remote thumbnails for the signed-in owner's timeline. Remote videos use a
single preview and duration. Count a phone original and its server backup once. Show progress and failures,
support cancellation, and keep matches separate from server actions and transfer eligibility.

## Updating itself

Immich² updates itself from the releases on [my GitHub](https://github.com/dunkelherzmann/immich2/releases), with
the wording and steps of Herb's Download Manager's Check for Updates. Pictures: `design/update-*.png`, layout in
`design/update.md`; the code is in `docs/design/two-way-sync.md`, "Updating itself".

- **When.** Once a day when the app starts, and whenever **Check for updates** is tapped. That row is the last one in
  Settings, under What's new, and shows the app's own version ("Immich² 3.4.3-immich2"). It asks GitHub's public API
  for the newest release (`/repos/dunkelherzmann/immich2/releases/latest`), sending only the address and a
  User-Agent naming the app and its version. The app reads GitHub; it never writes to it. A debug build never checks
  by itself.
- **Newer only.** A release is newer when its tag (`v3.4.4-immich2`, `v3.4.3-immich2.2`) names a higher version than
  the app's: first the upstream version, then the release number after `-immich2` (none counts as 0). Tags without
  `-immich2`, and a repository with no release yet, count as up to date. A check by hand that finds nothing says
  "Immich² 3.4.3-immich2 is the newest version" and "Checked just now on GitHub.", with **OK**.
- **Found.** "Immich² 3.4.4-immich2 is available", "You have 3.4.3-immich2.", the release's notes under "What's new",
  and **Skip this version** · **Later** · **Update**. Later asks again at the next day's check. Skip this version
  isn't offered again at start, but a later version is, and a check by hand still offers it.
- **Update** downloads the release's `.apk` (the only one; a release with none or several says so and downloads
  nothing), showing "Downloading Immich² 3.4.4-immich2" with "12.4 MiB of 98.6 MiB" and **Cancel**. Then it checks the
  file: its SHA-256 against the one GitHub publishes for it (for every file uploaded since June 2025), its package against `com.dnklhrzmnn.immich2` (this
  app's own), and its signing certificate against the running app's. Only then does it hand the file to Android's
  installer. The first time, Android asks to allow installs from Immich² (`REQUEST_INSTALL_PACKAGES`); then it asks
  to install the update. Android closes the app, replaces it and keeps its login and settings.
- **Refused.** Any failed check throws the file away and leaves the app as it is, under "The update couldn't be
  checked", with **Show release page** · **OK**: "The downloaded file's SHA-256 doesn't match the one GitHub
  publishes, …", "The downloaded app is com.example, not Immich², …", "The downloaded app isn't signed with
  Immich²'s key, …", each ending "so it was thrown away and this copy is unchanged." A network failure says "The
  update couldn't be downloaded", and an install Android stops says "Android didn't install the update", each with
  the reason and "This copy is unchanged." Cancelling Android's own prompt just closes it.
- A release is built for this with its number: `scripts/build-android.sh --release --release-number 2` makes
  `3.4.3-immich2.2` for the tag `v3.4.3-immich2.2` (`docs/design/release.md`).
- Kept in upstream's settings table under `immich2Update*` keys: when it last checked and the skipped version.
