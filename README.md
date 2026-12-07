<h1 align="center">Immich²</h1>

<p align="center">
  <b>The official Immich Android app, plus Server → phone: copy photos from your Immich server back to your phone.</b>
</p>

<p align="center">
  <img alt="Android" src="https://img.shields.io/badge/Android-3a3a3a?style=flat-square&logo=android&logoColor=white">
  <img alt="Based on v3.4.2" src="https://img.shields.io/badge/based%20on-v3.4.2-3a3a3a?style=flat-square">
  <img alt="AGPL-3.0 licence" src="https://img.shields.io/badge/licence-AGPL--3.0-3a3a3a?style=flat-square">
</p>

<p align="center">
  <a href="#why-it-was-created">Why</a> ·
  <a href="#whats-the-same">What's the same</a> ·
  <a href="#what-differs">What differs</a> ·
  <a href="#build-it">Build it</a> ·
  <a href="#credits-and-licence">Credits</a> ·
  <a href="https://github.com/dunkelherzmann">All of Herb's apps</a>
</p>

<br>

<p align="center">
  <img src="design/server-to-phone-5-result-light.png" alt="The Server → phone page after a scan: an intro box, the Scan step ticked with 'Found 134 assets (2.3 GB)', and the Download step with a Preview button" width="280">
  &nbsp;&nbsp;
  <img src="design/server-to-phone-7-selecting-dark.png" alt="The list of photos missing from the phone, in dark mode, ten of them selected, with a Download button at the bottom" width="280">
  <br>
  <sub>Server → phone after a scan, and the list of what's missing (design mockups).</sub>
</p>

<br>

## Why it was created

The official Immich app backs your phone up to your Immich server, but it can't sync the other way. A photo that's
on the server but not on the phone, taken on another device or deleted from the phone by mistake, has no way back
into the phone's gallery. Immich² was made to fix that.

## What's the same

Immich² is a clone of the official Immich v3.4.2 Android app. It has the same screens, the same wording and the same
features: the timeline, albums, sharing, search, the map, memories, the viewer and editor, widgets and settings.
**Backup works exactly as before.** It works with a normal Immich server (v3.4.x), with nothing to install or change
there.

## What differs

- **The name:** it calls itself Immich², with a small ² after the logo.
- **Its own app ID** (`com.herbertcisneros.immich2`), so it installs beside the official app, with its own login and
  settings.
- **Server → phone**, in Settings and in the account dialog, right after Free Up Space. **Scan** finds your photos
  and videos on the server that aren't on this phone. It matches them by content, not by name, so a renamed copy still
  counts as there. **Preview** lists them; pick the ones you want and tap **Download**. They go into the phone's
  gallery under `DCIM/Immich2`, in a folder for each server album. Nothing runs by itself, and your copies on the server
  stay as they are. In full: [SPECIFICATION.md](SPECIFICATION.md) §3.

## Build it

There's no release yet. To build the debug APK on macOS or Linux you need Flutter 3.47.2 in
`~/.local/share/flutter/3.47.2`, JDK 21, the Android SDK and Rust (rustup); `scripts/env.sh` says where each is
expected.

```bash
scripts/build-android.sh
```

The APK is then in `mobile/build/app/outputs/flutter-apk/app-debug.apk`.

## Credits and licence

Immich² is based on [Immich](https://immich.app) ([github.com/immich-app/immich](https://github.com/immich-app/immich))
by the Immich team, whose copyright it keeps. It is not affiliated with or endorsed by Immich. Like Immich, it's free
software under the [GNU Affero General Public License v3.0](LICENSE).

Provided as is, as a testing app: no support is offered.
