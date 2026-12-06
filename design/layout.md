# Immich²: layout of the new screen (rough mockup)

The rest of the app is upstream's v3.4.2 layout, unchanged (`SPECIFICATION.md` §1). This file covers only
**Server → phone** (§3). Mockup: `server-to-phone-<state>-<light|dark>.png` (412×915 dp at 2x). Annotated overview:
`server-to-phone-overview-<light|dark>.png`. Source: `server-to-phone-mockup.py`, rendered by
`render-server-to-phone.sh`. Why each part is there: `references.md`, by row number.

## Server → phone, top to bottom

1. **Android status bar** (the system's).
2. **App bar:** ← back · title "Server → phone" (centred) · Check now (refresh icon) · Select all (icon). The two
   icons are greyed out while a check or a download runs. Select all is shown only when there is a list.
3. **Status card** (only one shows at a time; it is absent when there is nothing to say):
   - checking (it replaces the whole list area): headline and a 3-step stepper ("Synced with the server", "Read this
     phone's gallery", "Fingerprinting photos on this phone: 1,240 of 5,300" with a bar), the first-check note, and
     Cancel;
   - downloading: "Downloading 3 of 24 · 41 MB of 310 MB", a bar, Pause and Cancel;
   - waiting: "Waiting for Wi-Fi" or "Waiting for charging" with "· 3 of 24 downloaded", a greyed bar, "Goes on by
     itself on Wi-Fi", Pause and Cancel;
   - done: "24 downloaded to DCIM/Immich2", "In the phone's gallery as the album Immich2", Show in gallery and Remove
     these copies;
   - error (§3.7): the message and its next step (Try again, Log in, Open settings, Finish fingerprinting).
4. **Summary:** "134 on the server, not on this phone" / "128 photos, 6 videos · 2.3 GB" / "Checked today at
   07:12", with ⓘ at the right ("What the check leaves out").
5. **Filter chips:** All · Photos · Videos · Album ▾.
6. **Grid**, grouped by month, newest first: each month header has a select circle on the right, 4 tiles per row,
   each tile with an empty circle at top left (✓ when chosen), the length or live badge at top right, and the pencil
   (edited on the server) at bottom right. During a download, a ring on each tile being downloaded.
7. **Bottom row:** "24 selected · 310 MB" (or "Nothing selected") · **Download** · **☰** (last slot). Before the
   first check, and while checking or downloading, the row holds only ☰.

**First-time empty state** (in place of 3–6): a picture, "Photos only on the server", three lines saying what
Immich² does, **Check now**, and "What the check leaves out".

## The ☰ menu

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
- **Entry points** (frames 7a, 7b): the account dialog row "Server → phone" after "Free up space", and the
  Backup page card "Server → phone" under Remainder.
