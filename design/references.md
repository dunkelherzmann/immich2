# Server → phone: the upstream part behind each element

Every element is an upstream Immich v3.4.2 widget, reused (dunkelherzmann's rule: upstream's UI and wording). Paths are under
`mobile/lib/` unless they start with `packages/`; `runtime/` is the study's `.investigation/runtime/`. Strings:
`layout.md` § Strings.

| # | Element (frame) | Upstream part it reuses | Changed |
|---|---|---|---|
| 1 | Settings row (1) | `SettingsCard` in `pages/common/settings.page.dart`, Free Up Space's neighbour; runtime/03-prelogin-settings.png | New row, icon `cloud_download_outlined` |
| 2 | Account dialog row (2) | `buildActionButton` in `widgets/common/app_bar_dialog/app_bar_dialog.dart` | New row after Free Up Space |
| 3 | Page app bar (3) | Settings sub-page AppBar, `centerTitle: false` (`pages/common/settings.page.dart:190`) | Title only |
| 4 | Intro box (3) | Free Up Space's intro (`widgets/settings/free_up_space_settings.dart:270-280`) | Our text |
| 5 | Stepper and step styles (3-5) | Free Up Space's `Stepper` and `styleForState` (`free_up_space_settings.dart:195-225, 402`) | Two steps (Scan, Download) instead of three |
| 6 | Notes as plain text (3) | Free Up Space's step descriptions (`subtitleStyle`) | Our text |
| 7 | Include archived (3) | `SettingsSwitchListTile` (`packages/ui/lib/src/components/settings/settings_switch_list_tile.dart`) | — |
| 8b | Scanning: spinner in the button's place, Cancel (4) | Free Up Space's 28 dp `CircularProgressIndicator` while scanning (`free_up_space_settings.dart:563-570`); Cancel as a `TextButton` (ConfirmDialog's, `widgets/common/confirm_dialog.dart`) | A progress line under the spinner |
| 8 | Scan / Rescan / Retry / Grant permission (3, 11, 12, 14) | Free Up Space's full-width `ElevatedButton.icon(Icons.search)` (`free_up_space_settings.dart:563-576`) | Label per state; Retry uses `Icons.refresh`, Grant permission has no icon (plain `ElevatedButton`) |
| 9 | Result line (5, 11) | `cleanup_found_assets_with_size` subtitle in primary w500 (`:521-535`) | Our words |
| 10 | Preview button (5) | Free Up Space's `OutlinedButton.icon(Icons.preview)` (`:640-646`) | — |
| 11 | Orange box (11-13) | Free Up Space's "nothing found" box (`:578-594`) | Also used for warnings |
| 12 | Preview page and timeline (6) | `presentation/pages/cleanup_preview.page.dart` with `Timeline`; `presentation/widgets/timeline/header.widget.dart`; `presentation/widgets/images/thumbnail_tile.widget.dart`; runtime/10-timeline.png | Not read-only: selection and the sheet are on; the title is a sliver app bar that fades while selecting, like `ImmichSliverAppBar` (`widgets/common/immich_sliver_app_bar.dart:50-54`), not CleanupPreview's Scaffold AppBar |
| 13 | Selection: pill, day check-circle, selected tile (7) | `presentation/widgets/timeline/multi_select_status_button.widget.dart`; `header.widget.dart:119-121`; `thumbnail_tile.widget.dart:56-102, 204-248` | — |
| 14 | Bottom sheet with Download (7) | `presentation/widgets/bottom_sheet/base_bottom_sheet.widget.dart`; `presentation/actions/download.action.dart` | Only the Download action |
| 15 | Download button (8, 10) | `presentation/widgets/action_buttons/download_status_floating_button.widget.dart`; runtime/13-after-download.png | — |
| 16 | Download page (9) | `presentation/pages/download_info.page.dart` (Clear all in `persistentFooterButtons`), `pages/common/download_task_tile.dart` | — |
| 17 | Toasts (10, 14, 15) | `ImmichToast` (`widgets/common/immich_toast.dart`) | Our messages |
| 18 | Way back | "Delete from device" on the timeline's sheet (`control_bottom_app_bar_delete_from_local`) | — |

## Album download sketches

dunkelherzmann supplied the Photos and Backup screens and requested the matching Android flow. The source for these controls is in this checkout.

| ID | Element | Source and decision |
| --- | --- | --- |
| A1 | Server → phone | dunkelherzmann's annotated Photos header fixes the position. His server and down arrow replace the example cloud. |
| A2 | Server albums and Select | Follow the selection card in `pages/backup/backup.page.dart` with server albums as the source. |
| A3 | Total, On this phone, Remaining | Keep Backup's three figures. The middle count includes copies already in the gallery. |
| A4 | Enable automatic downloads and Scan | Reverse the requested Backup switch. Keep the approved manual Scan reachable below it. |
| A5 | Server album list | Follow the list view in `pages/backup/backup_album_selection.page.dart`. Checkboxes and Save let users change several albums before applying them. |

### Touch targets on Android

The Photos app bar uses adjacent upstream action slots. The picker follows the contiguous checkbox rows of
Backup selection, and the footer uses Backup's stacked text buttons. Keep the whole row tappable, including its
padding. Inserting a dead strip between rows would break the original interaction and the extra space in the
toolbar crowds the wordmark at larger text sizes. Keep 48 dp targets here. On the 420 dpi emulator each full
target measured at least 126 pixels at font scale 1.3, with separate visible labels or icons.

Utilities and Review large files use the same adjoining ListTile targets as Android Settings. The visible
labels have space between them and tapping the padding still opens that row. Manage location leaves 8 dp
between photo tiles so taps near a photo's edge cannot select a neighbour.
