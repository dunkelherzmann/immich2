# Bugs

Bugs Herbert reports and bugs found in testing (marked *found in testing*), oldest first. Ticked in the change that fixes them.

- [ ] 2026-12-06 (Android) *found in testing*: **The update banner links to the official app's Play Store page.** When the server is newer than the app, "update" opens `play.google.com/…id=app.alextran.immich` (`constants.dart:46`, used by `server_update_notification.dart:32`), an app that isn't Immich². It should show no store link, or point to Immich²'s own releases.
- [x] 2026-12-06 (Android) *found in testing*: **Server → phone: unreadable photos shown as "not fingerprinted yet" when the page opens again.** After a finished scan that couldn't read some phone photos, reopening the page said they "aren't fingerprinted yet… Scan again to finish them", which a scan can't do. The page now remembers how many the last scan couldn't read.
- [x] 2026-12-06 (Android) *found in testing*: **Server → phone: Retry hidden after an unreachable server when an earlier result exists.** The Scan step closed after the error, so its Retry button was out of sight. The Scan step now stays open with Retry.
