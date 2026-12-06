# Bugs

Bugs Herbert reports and bugs found in testing (marked *found in testing*), oldest first. Ticked in the change that fixes them.

- [ ] 2026-12-06 (Android) *found in testing*: **The update banner links to the official app's Play Store page.** When the server is newer than the app, "update" opens `play.google.com/…id=app.alextran.immich` (`constants.dart:46`, used by `server_update_notification.dart:32`), an app that isn't Immich². It should show no store link, or point to Immich²'s own releases.
