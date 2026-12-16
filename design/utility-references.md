# Utilities sources

dunkelherzmann chose the three tools and their order from Immich web. Immich Android supplies the controls, following the clone exception in design rule 2. Source paths below refer to the checked-in Immich v3.4.2 files. Android paths start at `mobile/lib/`, web pages at `web/src/routes/(user)/utilities/`. All labels use `i18n/en.json`. These are source references only.

| Picture | Shipped reference and terms | Decision |
|---|---|---|
| U1 | Android `presentation/pages/library.page.dart`, quick access items Folders, Locked Folder, Partners | Add Utilities using the same leading icon and full row. Keep Partners with its people. |
| U2 | Web `UtilitiesMenu.svelte`, Review duplicates, Review large files, Manage location. Android `pages/common/settings.page.dart` | Use a left aligned app bar and a single native list. Leave out the other tools at dunkelherzmann's request. |
| U3 | Web `duplicates/` page, DuplicateAsset and DuplicatesCompareControl, Duplicates, Previous, Next, Keep, Trash, Keep All, Stack. Android `widgets/common/confirm_dialog.dart` | Adapt group comparison to two columns with a count on the final action. |
| U4 | Web `large-files/` page and LargeAssetData, Large Files. Android `presentation/widgets/asset_viewer/asset_viewer.page.dart` | Use phone rows and open the viewer for details. |
| U5 | Web `geolocation/+page.svelte`, No GPS, Choose on map. Android `presentation/actions/edit_location.action.dart` and `widgets/common/location_picker.dart` | Select thumbnails before opening the native picker. Put the selection count on the action. |
| U6 | Android `widgets/settings/free_up_space_settings.dart` progress indicator, upstream Loading, Retry, errors.unable_to_resolve_duplicate and no_duplicates_found | Reuse the status area for mutually exclusive states. |
