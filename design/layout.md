# Immich²: layout of the new screen (rough mockup)

The rest of the app is upstream's v3.4.2 layout, unchanged (`SPECIFICATION.md` §1). This file covers only
**Server → phone** (§3). Mockup: `server-to-phone-<state>-<light|dark>.png` (412×915 dp at 2x). Annotated overview:
`server-to-phone-overview-<light|dark>.png`. Source: `server-to-phone-mockup.py`, rendered by
`render-server-to-phone.sh`. Why each part is there: `references.md`, by row number.

## Server → phone, top to bottom

1. **Android status bar** (the system's).
2. **App bar**, in upstream's look (its Backup page): ‹ back · title "Server → phone" (centred) · Check now (refresh
   icon) · Select all (icon), all in the primary colour. On the first-time screen the bar has no Check now: the
   screen's own button is the only one. The bar is tonal (M3's scrolled colour) so it stands apart
   from the list in light and dark. The two icons are greyed out while a check or a download runs. Select all is shown
   only when there is a list.
3. **Status card** (only one shows at a time; it is absent when there is nothing to say):
   - checking (it replaces the whole list area): headline and a 3-step stepper ("Synced with the server", "Read this
     phone's gallery", "Fingerprinting photos on this phone: 1,240 of 5,300" with a bar), the note "It looks at every
     folder on this phone, not only the backed-up ones. The first check takes some minutes and uses battery; later
     checks only look at new photos.", and Cancel;
   - downloading: "Downloading 3 of 24 · 41 MB of 310 MB", a bar, Pause and Cancel;
   - waiting: "Waiting for Wi-Fi" or "Waiting for charging" with "· 3 of 24 downloaded", a greyed bar, the note "Goes
     on by itself on Wi-Fi." (or "when the phone charges."), Pause and Cancel; tiles still to come keep the queued
     ring (the paused mark is only for Pause);
   - paused (after Pause): "Paused · 3 of 24 downloaded", "Nothing is lost: Resume goes on where it stopped.", Resume
     (filled) and Cancel;
   - fingerprinting unfinished (the check was cancelled during step 3): "4 photos on this phone aren't fingerprinted
     yet, so the list may show some that are here." and Finish fingerprinting;
   - done: "24 downloaded to DCIM/Immich2", "In the phone's gallery as the album Immich2", Show in gallery and Remove
     these copies;
   - error (§3.7): the message and its next step (Try again, Log in). "Not enough space…" has no button: nothing
     starts, and it goes when the selection gets small enough.
   Buttons inside these cards are text only; only Check now (empty states) and Download carry an icon.
4. **Summary** (also shown under a progress card): "134 on the server, not on this phone" / "128 photos, 6 videos · 2.3 GB" / "Checked today at
   07:12", with ⓘ at the right ("What the check leaves out").
5. **Filter chips:** All · Photos · Videos · Album ▾.
6. **Grid**, grouped by month, newest first: each month header has a select circle on the right, 4 tiles per row,
   each tile with an empty circle at top left (✓ when chosen), the length or live badge at top right, and the pencil
   (edited on the server) at bottom right. During a download, a ring on each tile being downloaded.
7. **Bottom row:** "24 selected · 310 MB" (or "Nothing selected") · **Download** · **☰** (last slot). Before the
   first check, and while checking or downloading, the row holds only ☰.

**Full-screen messages** (in place of 3–6, ☰ still last in the bottom row):

- **First time:** a picture, "Photos only on the server", four lines saying what Immich² does ("…with every photo on
  this phone…"), **Check now**, "The first check takes some minutes.", and "What the check leaves out".
- **Only some photos allowed** (Android's "selected photos only", frame 6c): "Immich² sees only some photos", why
  that stops a true check, **Allow all photos** (Android asks to confirm). No list is shown: it would list many
  photos that are already here.
- **No photo access** (frame 6f): "Immich² can't see your photos", why it needs them, **Open settings** ("Opens
  Android's settings for Immich²").
- **Nothing missing:** "Everything is on this phone", "Checked today at 07:12" and the ⓘ link.

**On a tile** (§3.7): a retry ring ("Failed — retrying"), a red ! ("Couldn't download: <reason>", Retry under it on
long-press), and an amber ⚠ at bottom right ("Saved, but the file differs from the server's copy"). Items gone from
the server leave the list with a snackbar ("2 are no longer on the server: removed from the list").

**ⓘ What the check leaves out** (a dialog near the top, frame 3d): *Not listed:* the server's trash, the locked
folder, partners' and other people's shared-album photos, external libraries, archived photos unless Include archived
is on. *Listed, though you may have them:* photos on an SD card that isn't in the phone, photos another app keeps
only in its cloud. *No check at all:* with access to only some photos, Immich² asks you to allow all of them (6c). Then: Immich² fingerprints every photo and
video on this phone, in every folder, not only the backed-up ones; names don't count. OK.

**Album ▾** opens a sheet: All albums (chosen), then each server album the missing items are in, and "Not in an
album", each with its count.

**Long-press labels** (frames 3b and 4e draw several together; Android shows one at a time): Check now · Select all · ⓘ What
the check leaves out · ☰ Menu · month circle "Select all in November" / "Deselect November" · pencil "Edited on the
server: the original is downloaded" · ring "Downloading" / "Waiting" / "Paused" / "Saved and checked".

**Android's own** (not drawn): the Folder picker (the system's folder chooser), the confirmation for Remove these
copies, the photo-access prompt, and the download notification.

## The ☰ menu

Drawn in frame 3c, opened from ☰ in the bottom row:

1. Check now
2. Select all / Deselect all
3. Server → phone settings… (the sheet: Only on Wi-Fi · Only while charging · Folder · Keep server albums · Include
   archived)
4. What the check leaves out

There is no Quit item: Android apps have none (back and the system's recents close them). Herbert's ☰ rule for phones
(design.md rule 2) has no Quit line for Android.

## Way back for each action that changes data

| Action | Way back |
|---|---|
| Download | Cancel stops what is left. **Remove these copies** (done card) moves the copies to the phone's trash after Android's own confirmation, and the phone's trash can restore them. The server is never touched. |
| Change a setting | Switch it back. Nothing already downloaded moves. |
| Check now | Nothing to undo: it only reads the server and the phone and fingerprints photos on the phone. |

## Other points

- **Words per system:** Android only, so none differ.
- **Remembered:** the last result and when it was taken, the chosen filter chip, and the five settings. The selection
  is not remembered (nothing is selected on opening).
- **Leaving the screen:** back clears a selection first, then leaves. A running check is cancelled on leaving (it is
  quick to start again). A running download goes on in the background with its notification ("Immich²: downloading
  3 of 24", Pause and Cancel).
- **Command line / MCP:** the app has none. Every action of the feature is on this screen or in its ☰ menu.
- **Entry points** (frames 7a, 7b, redrawn from upstream's runtime pictures): the account dialog row "Server →
  phone" after "Free up space", and the Backup page card "Server → phone" under Remainder, styled like its
  neighbours ("134 assets", upstream's word on that page), with a "View Details ›" row like Remainder's, since it
  opens the screen.

## Open question for Herbert

Upstream's own screens (timeline, Backup page) have no ☰, and the spec keeps them unchanged. Does the phone ☰ rule
cover them in Immich², or only this new screen? Here ☰ repeats Check now, Select all and ⓘ and is the only way to the
settings sheet.
