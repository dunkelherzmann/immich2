# Immich² specification

Immich² is an Android app for Immich photo servers. It is a spin of the official Immich mobile app (upstream
**v3.4.2**, github.com/immich-app/immich, AGPL-3.0): it does everything the official app does, and adds one thing the
official app lacks, **Server → phone**: on request, it lists the photos and videos that are on the server but not on
the phone and downloads the ones the user picks into the phone's gallery.

**Herbert's rule** (2026-12-06, his words): *"No☰, immich2 should be an immich clone + server to phone sync, keep
original ui and original wording".* So Immich² keeps upstream's screens, layout, icons and words unchanged; the only
change to them is the name, **Immich²** (§2). The one new feature, Server → phone (§3), is placed where the official
app keeps the same kind of thing, built from upstream's own widgets, and uses upstream's own strings wherever one
exists. No ☰ or menu of Immich²'s own.

Status: **spec for approval.** §1–2 describe the build today; §3 is the new feature, not built yet; its screen's
mockup is in `design/` (W1's, being redrawn to Herbert's rule below). How the code fits: `docs/design/two-way-sync.md`.

## 1. Everything the official app does

Immich² keeps every feature of the official v3.4.2 Android app, unchanged: logging in to an Immich server (password,
OAuth, passkeys), the timeline, albums, sharing, partners, search, map, memories, people, the locked folder, the
viewer and editor, trash, favourites and archive, the home-screen widgets, local network switching, "Free up space",
and the settings. The full list, with screens, is in the study (`docs/study/`, W1).

**Backup and upload are unchanged:** which albums are backed up, background and foreground backup, the Wi-Fi,
cellular and charging rules, and how duplicates are skipped (by checksum) work exactly as in the official app. Server →
phone (§3) never changes them.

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
- It installs **beside** the official app (its own application ID, `com.herbertcisneros.immich2`), with its own
  login, settings and database. Its widgets open Immich² through its own link scheme, `immich2://`; it also answers
  upstream's `immich://` links, so Android may ask which of the two apps should open one. The same holds for the
  OAuth login's return link (`app.immich:///oauth-callback`), which both apps register: with the official app
  installed too, an OAuth login may finish in the wrong app (password login is unaffected).
- Folder, package and file names use `immich2` (no "²"), e.g. the download folder `DCIM/Immich2`.
- A check (`scripts/immich2_name.py check`, run by `scripts/check.sh`) fails the build's checks when any text the app
  shows still names the app "Immich" alone.

## 3. Server → phone (new)

It follows **Herbert's rule** (top of this file): it is built like the official app's own **Free Up Space** page (a
page of Settings, `widgets/settings/free_up_space_settings.dart`), with upstream's widgets, icons and words. There is
no ☰ or ⋮ menu of Immich²'s own. Words in "quotes" below are upstream's own strings where upstream has one (its key in
`i18n/en.json` in brackets); the few new ones, for what upstream has no words for, are marked *new* and go to
`i18n/en.json` under `immich2_` keys.

### 3.1 Where it is

Where upstream keeps Free Up Space, its closest neighbour:

- **Settings**: a row "Server → phone" (*new*) with the subtitle "Download photos and videos that are only on the
  server" (*new*), right after "Free Up Space" [`free_up_space`].
- **Account dialog** (the avatar in the app bar): a row "Server → phone" right after "Free Up Space", with the same
  kind of icon row upstream uses there.

Nothing else changes on upstream's screens (no card on the Backup page). Nothing runs on its own: the check and every
download start only when the user asks.

### 3.2 The page, top to bottom

Laid out like Free Up Space's page: an app bar with back and the title, then:

1. **Description** (*new*): "Find the photos and videos on the server that aren't on this phone, and download the ones
   you choose to this phone's gallery. Your copies on the server stay as they are."
2. **Notes**, as plain text under it, the way Free Up Space shows its own (*new*, one line each): what is left out
   (§3.3), and that the first scan fingerprints every photo on the phone and can take some minutes.
3. **Option**, as upstream's switch tile: "Include archived" [`include_archived`], off by default. That is the only
   choice: where downloads go is fixed (§3.5).
4. **Scan** [`scan`] button. While it runs: "Scanning" [`scanning`] with a progress line per step and "Cancel"
   [`cancel`] (§3.3).
5. **Result**: "Found 134 assets (2.3 GB)" (*new*, upstream's "Found … backed up assets" says the opposite), then the
   grid of the missing items (§3.4). When nothing is missing: "No assets to show" [`no_assets_to_show`].
6. **Download** [`download`] button at the bottom, enabled once something is selected (§3.5).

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

The page keeps the last result and when it was taken, so it opens on it next time.

### 3.4 The list and selecting

- Thumbnails in upstream's timeline grid, grouped by month, newest first; videos show their length, live photos their
  badge, as on the timeline.
- Tapping a thumbnail opens it in upstream's viewer (from the server) to look at before choosing.
- Selecting works as on the timeline: long-press selects, tap adds or removes, each month header selects its month;
  "Select all" [`select_all`] / "Deselect All" [`deselect_all`] select everything. Nothing is selected when the list
  opens.
- The bottom shows what is chosen ("24 selected · 310 MB", *new*) and **Download**.

### 3.5 Downloading

**Download** saves the chosen items into the phone's gallery, through upstream's own download (the same one as the
viewer's "Download" [`download`]):

- **Where (Herbert: "immich2 should recreate the albums on the server in the phone"):** each downloaded item that
  belongs to a server album is saved into a phone album of the same name: the folder `DCIM/Immich2/<album name>`,
  which the phone's gallery shows as that album. Items in no server album go to `DCIM/Immich2` itself (Herbert:
  "using DCIM/Immich2 for photos and videos with no album is fine"), shown as the album "Immich2".
  - An item in several server albums is saved **once**, in its first album (the oldest of them, by when it was made on the server),
    with no duplicate copies. The notes (§3.2) say so (*new*): "A photo in several albums is saved once, in the first
    one."
  - Photos already on the phone are never moved or copied into album folders: only downloads land there.
  - Album names that aren't valid folder names are made safe (characters Android refuses, such as `/`, replaced;
    leading dots and trailing spaces removed; an empty result becomes "Album"), and two server albums with the same
    name get a suffix: `Trip`, `Trip (2)`.
  - **Commander defaults Herbert can change:** first album only (not a copy per album), no moving of photos already
    on the phone, and the folder-name rules above.
- **What:** the original file, byte for byte [`download_original`]. For a photo edited on the server, the original
  (unedited) file is downloaded. A live photo downloads its still and its video.
- **Date:** the copy keeps the photo's taken date, so the phone's gallery sorts it where it belongs.
- **Checked:** each saved file's fingerprint is compared with the server's. A match shows it in the timeline as one
  photo that is both on the server and on the phone, and removes it from the list.
- **Never uploaded again:** the copies match the server's fingerprints, so backup skips them, even when the
  `DCIM/Immich2` albums are selected for backup.

**Progress** uses upstream's download words and notification: "Downloading" [`downloading`], "Download paused"
[`download_paused`], "Waiting to retry" [`download_waiting_to_retry`], "Download complete" [`download_complete`],
"Download failed" [`download_failed`], with "Pause" [`pause`], "Resume" [`resume`], "Cancel" [`cancel`] and "Retry"
[`retry`]. It goes on with the app in the background or closed. Cancel stops what is left; what is already downloaded
stays.

**When it's done:** "24 downloaded to DCIM/Immich2, in 3 albums" (*new*). The way back is the phone's own gallery: the copies are
ordinary photos there and can be deleted like any other; the server is never touched.

### 3.6 Choices

Only the switch tile on the page (§3.2): **Include archived**. Where downloads go is fixed (§3.5). Downloads follow
upstream's own download, which has no Wi-Fi, charging or folder choices, so Server → phone has none either. Backup's
Wi-Fi and charging settings are separate and unchanged.

### 3.7 Errors (each names the cause and the next step)

Upstream's words where it has them ("Retry" [`retry`], "Download failed" [`download_failed`], "Waiting to retry"
[`download_waiting_to_retry`], "Grant permission" [`grant_permission`], "Cancel" [`cancel`]); the messages themselves are
*new* unless a key is given.

| When | Message | What happens |
|---|---|---|
| Server unreachable during the scan | "Can't reach the server at <address>. Check the connection and try again." | The last result stays; **Retry**. |
| Logged out / session expired | Upstream's own: the app returns to its login page, as anywhere else in the app. | — |
| Not enough space | "Not enough space on this phone: 310 MB needed, 120 MB free. Free some space or choose fewer items." | Nothing starts. |
| A download fails (network) | "Waiting to retry", then "Download failed" | Upstream's download retries; then the item shows **Retry**. |
| Gone from the server meanwhile | "No longer on the server" | Removed from the list. |
| Saved file differs from the server's | "Saved, but the file differs from the server's copy" | The file is kept; the item stays listed with a warning. |
| No permission to the gallery | Upstream's own permission page and "Grant permission" | As upstream does for backup. |
| Only "selected photos" allowed | "Immich² needs access to all photos and videos to compare this phone with the server. With access to selected photos only, it would list photos that are already here." | Nothing starts; **Grant permission** (Android asks to allow all). |
| Files the phone lists but can't open (SD card removed, cloud-only files) | "12 photos on this phone couldn't be read (an SD card or cloud storage), so the list may show some that are already here." | The list is shown with this warning above it. |
| Scan cancelled while fingerprinting | "4 photos on this phone aren't fingerprinted yet, so the list may show some that are already here." | **Scan** again finishes them. |

### 3.8 Not in this feature

No automatic or scheduled downloads, no deleting on either side, no phone → server changes (backup does that,
unchanged), no partners' photos, no menu or settings of its own beyond §3.6, and no change to any upstream screen
other than the two entry rows (§3.1).

## 4. Platforms

Android 8.0 and later (upstream's minimum, API 26). iOS is not built: Immich² is Android only.

## 5. Build and tests

`CLAUDE.md` has the commands. `scripts/check.sh` runs the name check and upstream's mobile unit tests; Server → phone
gets its own tests (`docs/design/two-way-sync.md` §7), run on the emulator against a local test server with a test
account and test media.
