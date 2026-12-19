<h1 align="center">Immich²</h1>

<p align="center">
  <b>Keep Immich albums on your Android phone or restore just the photos and videos you choose.</b>
</p>

<p align="center">
  <img alt="Android" src="https://img.shields.io/badge/Android-3a3a3a?style=flat-square&logo=android&logoColor=white">
  <img alt="Based on v4.0.0" src="https://img.shields.io/badge/based%20on-v4.0.0-3a3a3a?style=flat-square">
  <img alt="AGPL-3.0 licence" src="https://img.shields.io/badge/licence-AGPL--3.0-3a3a3a?style=flat-square">
</p>

<p align="center">
  <a href="#restore-from-server">Restore from Server</a> ·
  <a href="#whats-the-same">What's the same</a> ·
  <a href="#what-else-differs">What else differs</a> ·
  <a href="#build-it">Build it</a> ·
  <a href="#credits-and-licence">Credits</a> ·
  <a href="https://github.com/dunkelherzmann">All of Herb's apps</a>
</p>

## Restore from Server

The official Immich app backs up your phone to your server. Immich² also lets you restore your albums
to a new Android phone. Choose the albums you want in your gallery and Immich² downloads the missing
originals. You can keep those albums up to date automatically or bring back a single photo or video.

<p align="center">
  <img src="docs/design/restore-toolbar.png" width="540" alt="Photos toolbar with the Restore from Server drive icon just left of the Backup cloud">
  <br>
  <sub>In Photos, tap the drive with the down arrow just left of Backup.</sub>
</p>

You can also open **Restore from Server** from Settings or your account menu.

<p align="center">
  <img src="docs/design/restore-albums.png" width="240" alt="Restore from Server with Select beside Server albums and automatic downloads turned off">
  &nbsp;
  <img src="docs/design/restore-counts.png" width="240" alt="Home/Garden and Trip selected, with all four files on this device and zero remaining">
  &nbsp;
  <img src="docs/design/restore-manual.png" width="240" alt="Manual restore showing the DCIM destination, Include archived switch and Scan button">
  <br>
  <sub>Choose server albums, check what's missing or scan for individual photos and videos.</sub>
</p>

### Keep albums on your phone

1. Tap **Select** beside **Server albums**, choose your albums and tap **Save**.
2. Check how many files are already on your phone. Tap **Remainder** to see which ones are missing.
3. Turn on **Enable automatic downloads** to copy the missing originals and pick up new additions.
   This switch starts off and works independently of Backup.

In the middle screenshot, *Home/Garden* and *Trip* contain four unique files. All four are already
on the phone, so **Remainder** is zero. A photo in both albums counts once. Immich² recognises
an identical copy anywhere in your gallery, even if you renamed it.

Automatic downloads skip archived items. Android decides when background downloads run.

**To keep a photo off your phone**, deselect every album that contains it before deleting the local copy.
Otherwise the next sync can bring it back. Deleting the local copy leaves the server original alone. Turning off automatic
downloads stops new batches, but queued downloads can finish.

### Restore individual photos or videos

Tap **Choose individual photos and videos**. Turn on **Include archived** if needed, then tap **Scan**.
Open **Preview**, select what you want and tap **Download**.

### Where files go

Immich² saves restored originals directly under your phone's **DCIM** folder. Existing copies stay
where they are.

| Restored file | Destination |
| --- | --- |
| A photo from the *Travel* album | `DCIM/Travel/` |
| A video that belongs to no album | `DCIM/` |

If a file belongs to several albums, Immich² saves it once, in the oldest album's folder.
Automatic downloads consider only the albums you selected.

[How Restore from Server matches files and handles downloads](SPECIFICATION.md#3-restore-from-server-new)

## What's the same

Immich² is a clone of the official Immich v4.0.0 Android app. It has the same screens, the same wording and the same
features: the timeline, albums, sharing, search, the map, memories, the viewer and editor, widgets and settings.
**Backup works exactly as before.** It works with a normal Immich server (v3.4.x), with nothing to install or change
there.

## What else differs

- **The name:** it calls itself Immich², with a small ² after the logo.
- **Its own app ID** (`com.dnklhrzmnn.immich2`), so it installs beside the official app, with its own login and
  settings. If you installed an earlier Immich² release with a different app ID, Android keeps both
  copies. Sign in again and check your Backup and Restore settings before enabling automatic transfers.
- **Utilities**. Open Library → Utilities to review duplicates, find large files or change where photos were taken.
  These tools use your current Immich login. In Review duplicates, tap **Scan** to compare photos and videos on your phone. Turn on **Remote Assets** to compare server previews too. Similarity suggestions are for review only.

## Build it

[Download the signed Android APK](https://github.com/dunkelherzmann/immich2/releases/latest) for a 64-bit ARM phone running Android 8 or later. The release page includes installation steps and checksums.

To build the debug APK on macOS or Linux you need Flutter 3.47.2 in
`~/.local/share/flutter/3.47.2`, JDK 21, the Android SDK and Rust (rustup); `scripts/env.sh` says where each is
expected.

```bash
scripts/build-android.sh
```

The APK is then in `android/build/app/outputs/flutter-apk/app-debug.apk`.

## Credits and licence

Immich² is based on [Immich](https://immich.app) ([github.com/immich-app/immich](https://github.com/immich-app/immich))
by the Immich team, whose copyright it keeps. It is not affiliated with or endorsed by Immich. Like Immich, it's free
software under the [GNU Affero General Public License v3.0](LICENSE).

Provided as is, as a testing app: no support is offered.

### Utilities

Open **Library → Utilities** to review duplicates, browse your largest files or change a location.
The app uses your existing Immich login. Immich suggests which copies to keep. You can change
the selection for each group. **Deduplicate All** uses the server's suggestions across all groups
and moves the other copies to the server's Trash after you confirm. **Keep All** clears all groups
from review and keeps every file. The copies you keep stay in their own albums.
When you change a location for several photos, they all get the same coordinates.
