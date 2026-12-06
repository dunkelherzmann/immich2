# Immich² specification

Immich² is an Android app for Immich photo servers. It is a spin of the official Immich mobile app (upstream
**v3.4.2**, github.com/immich-app/immich, AGPL-3.0): it does everything the official app does, and adds one thing the
official app lacks, **Server → phone**: on request, it lists the photos and videos that are on the server but not on
the phone and downloads the ones the user picks into the phone's gallery.

Status: **spec for approval.** §1–2 describe the build today; §3 is the new feature, not built yet; its screen's
mockup is in `design/` (to be drawn). How the code fits: `docs/design/two-way-sync.md`.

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

### 3.1 Where it is

- **Profile menu** (the avatar in the app bar): "Server → phone", beside "Free up space".
- **Backup page**: a card "Server → phone — Photos and videos on the server that aren't on this phone", under the
  backup cards.

Nothing runs on its own: the check and every download start only when the user asks.

### 3.2 The check

The screen opens on its last result ("Last checked today at 07:12") or, the first time, on an empty state with a
**Check now** button.

**Check now** does, with one progress line per step and a **Cancel** button:

1. "Syncing with the server…": brings the app's copy of the server's library up to date (the same sync the timeline
   uses).
2. "Reading this phone's gallery…". This needs access to **all** photos and videos: under Android's "selected
   photos only" access the phone would look emptier than it is and the list would show photos that are already here,
   so the check doesn't start (see §3.7).
3. "Fingerprinting photos on this phone: 1,240 of 5,300": works out the checksum (SHA-1 fingerprint) of each photo
   and video on the phone that doesn't have one yet, in every album of the phone, not only the backed-up ones. The
   first check on a full phone can take some minutes; later ones only look at new photos. This never adds an album to
   backup.

**What counts as missing:** a photo or video **of the user's own** on the server whose fingerprint matches **no**
photo or video on the phone. Names are never compared: a renamed copy on the phone counts as present, and two
different photos with the same file name are both listed if only one is on the phone.

Left out of the list, each said in the screen's ⓘ hover text: photos in the server's trash; the locked folder;
partners' photos and other people's photos in shared albums (they are theirs, not the user's library); photos in
external libraries (the server has no fingerprint of their content). Archived photos are left out unless **Include
archived** is on.

### 3.3 The list

- A summary line: "**134 on the server, not on this phone** · 128 photos, 6 videos · 2.3 GB".
- Thumbnails in a grid grouped by month, newest first, like the timeline; videos show their length, live photos
  their badge.
- Filters (chips above the grid): **All**, **Photos**, **Videos**, and an **Album** picker (the server albums the
  missing items belong to).
- Tapping a thumbnail opens it full-screen (from the server) to look at before choosing.

### 3.4 Selecting

- Tap a thumbnail to select it; tap again to deselect. Long-press and drag selects a range.
- Each month header has **Select all / Deselect**; the app bar has **Select all** (everything the filters show).
- The bottom bar shows what is chosen: "**24 selected · 310 MB**" and the **Download** button. Nothing is selected
  when the list opens.

### 3.5 Downloading

**Download** saves the chosen items into the phone's gallery:

- **Where:** the folder `DCIM/Immich2`, which the phone's gallery shows as the album "Immich2". With **Keep server
  albums** on, an item in a server album goes to `DCIM/Immich2/<album name>` (the first album when it is in several).
- **What:** the original file, byte for byte. For a photo edited on the server, the original (unedited) file is
  downloaded; the list marks such photos "edited on the server". A live photo downloads its still and its video.
- **Date:** the copy keeps the photo's taken date, so the phone's gallery sorts it where it belongs.
- **Checked:** each saved file's fingerprint is compared with the server's. A match shows it in the Immich² timeline
  as one photo that is both on the server and on the phone, and removes it from the list.
- **Never uploaded again:** the copies match the server's fingerprints, so backup skips them, even when the
  `DCIM/Immich2` album is selected for backup.

**Progress:** a bar above the grid ("Downloading 3 of 24 · 41 MB of 310 MB"), a ring on each thumbnail, **Pause** and
**Cancel**. It goes on with the app in the background or closed, with an Android notification ("Immich²:
downloading 3 of 24") that has Pause and Cancel. Cancel stops what is left; what is already downloaded stays.

**When it's done:** "24 downloaded to DCIM/Immich2" with **Show in gallery** and **Remove these copies** (the way
back: it moves the copies to the phone's trash, after Android's own confirmation; the server is never touched).

### 3.6 Choices (⋮ menu → Server → phone settings)

| Choice | Default | Hover text |
|---|---|---|
| Only on Wi-Fi | on | Download only on Wi-Fi; on mobile data, wait ("Waiting for Wi-Fi"). |
| Only while charging | off | Download only while the phone is charging; otherwise wait ("Waiting for charging"). |
| Folder | `DCIM/Immich2` | Where the copies go on the phone. |
| Keep server albums | off | Put each item in a folder named after its server album. |
| Include archived | off | List archived photos too. |

They are Immich²'s own choices: backup's Wi-Fi and charging settings are separate and unchanged.

### 3.7 Errors (each names the cause and the next step)

| When | Message | What happens |
|---|---|---|
| Server unreachable during the check | "Can't reach the server at <address>. Check the connection and try again." | The last result stays; **Try again**. |
| Logged out / session expired | "Log in again to check the server." | Opens the login page. |
| Not enough space | "Not enough space on this phone: 310 MB needed, 120 MB free. Free some space or choose fewer items." | Nothing starts. |
| A download fails (network) | The item shows "Failed — retrying" | Retried 3 times, then "Couldn't download: <reason>" with **Retry**. |
| Gone from the server meanwhile | "No longer on the server" | Removed from the list. |
| Saved file differs from the server's | "Saved, but the file differs from the server's copy" | The file is kept; the item stays listed with a warning. |
| No permission to the gallery | "Immich² needs access to photos and videos to compare and save them." | **Open settings**. |
| Only "selected photos" allowed | "Immich² needs access to all photos and videos to compare this phone with the server. With access to selected photos only, it would list photos that are already here." | Nothing starts; **Open settings**. |
| Files the phone lists but can't open (SD card removed, cloud-only files) | "12 photos on this phone couldn't be read (an SD card or cloud storage), so the list may show some that are already here." | The list is shown with this warning above it. |
| Fingerprinting interrupted | "4 photos on this phone aren't fingerprinted yet, so the list may show some that are already here." | **Finish fingerprinting**. |

### 3.8 Not in this feature

No automatic or scheduled downloads, no deleting on either side (except **Remove these copies**), no phone → server
changes (backup does that, unchanged), no partners' photos.

## 4. Platforms

Android 8.0 and later (upstream's minimum, API 26). iOS is not built: Immich² is Android only.

## 5. Build and tests

`CLAUDE.md` has the commands. `scripts/check.sh` runs the name check and upstream's mobile unit tests; Server → phone
gets its own tests (`docs/design/two-way-sync.md` §7), run on the emulator against a local test server with a test
account and test media.
