# Scan in Review duplicates

Add Scan at the right of the Duplicates app bar, available even when the server has no groups. Open this read-only comparison. Back returns to the same server group.

```text
‹  Scan

   On this device
   Remote Assets                       [on]
   Preview
                                    [ Scan ]

   ─────────────────────────────────────────
   Previous          1 / 4             Next

                  Matches
          Similar photos

   ┌───────────────┐    ┌───────────────┐
   │               │    │               │
   │    preview    │    │    preview    │
   │               │    │               │
   └───────────────┘    └───────────────┘
         Local                Remote
      IMG_45.heic           IMG_45.jpg
      4000 × 3000           1600 × 1200
```

Start with scope and Scan only. Remote previews require opt-in. During a scan show progress and Cancel. A failure shows Retry, an empty result shows zero matches. Disclose skipped files. Reset results if scope changes.

Label the evidence on each pair. Use Identical files, Similar photos, Similar video frames or Similar video previews. Distinguish sampled video frames from a single poster. No keeper selection, stacking, Trash or bulk actions. Changing pages never changes sync.

Reuse the pager and wrapping comparison in [Utilities U3](utility-references.md) and `mobile/lib/immich2/utilities/duplicates.dart`. Keep touch targets at least 48 dp, 8 dp apart. Wrap long names, allow vertical scrolling and stack narrow columns at large type. Use the Android theme in both modes.

dunkelherzmann requested exact and similar photos and videos. Krokiet's `src/connect_scan/` separates media tools. Keep their evidence distinct in one phone view. Immich's `i18n/en.json` supplies Scan, Matches, Checksum, Preview, Previous and Next. The separate read-only view keeps these suggestions clear of Immich's server actions.
