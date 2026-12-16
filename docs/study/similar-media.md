# Duplicate detection on Android

Read-only source comparison, 16 December 2026. Paths refer to [Czkawka including Krokiet](https://github.com/qarmin/czkawka/tree/69f2ea7aecddce0a5d327046117f98bfe24fe504) at 69f2ea7 and Immich² **before this change** at 3efbc22fe, which includes [Immich server v3.4.2](https://github.com/immich-app/immich/tree/v3.4.2/server/src). Line references below are source observations. Judgments about fit are inferences.

## Compare

| Lens | Outside source, read | Immich² baseline, read | Implication for Android, inferred |
| --- | --- | --- | --- |
| Worse | Krokiet builds a file hash scan in `krokiet/src/connect_scan/duplicate.rs:35-46`. The core groups by size and supports preliminary and full hashing in `czkawka_core/src/tools/duplicate/core.rs:259,444,661`. | `mobile/lib/immich2/utilities/duplicates.dart:19-24` loads server groups only. `mobile/lib/immich2/server_to_phone/missing_assets.repository.dart:80` already compares local checksums for restore. | Two equal phone files outside server groups cannot appear together in this review. Reuse indexed content checksums. A single phone copy and its server backup are expected. |
| Worse | `krokiet/src/connect_scan/similar_images.rs:33-56` configures the image scan. `czkawka_core/src/tools/similar_images/core.rs:40,218-223,250-253` uses perceptual hashes and a Hamming distance tree. | `mobile/lib/immich2/utilities/duplicates.dart:19-24` depends on groups returned by the account. `server/src/services/duplicate.service.ts:322,347-358` requires enabled detection and an embedding. | Review misses phone-only re-encodings and resized versions. A visual fingerprint can flag these even without server machine learning. |
| Worse | `krokiet/src/connect_scan/similar_videos.rs:36-57` configures the video scan. `czkawka_core/src/tools/similar_videos/core.rs:13,56-73` gives similario_core several controls including duration tolerance and minimum matching windows. | `server/src/services/smart-info.service.ts:103,116` encodes a preview with CLIP. `server/src/repositories/duplicate.repository.ts:194-218` compares embedding distances. `mobile/lib/immich2/utilities/duplicates.dart:20` consumes those groups. | A common opening frame can be misleading. The existing review has no independent check across a phone video's timeline. |
| Same | Immich checks owner-scoped file checksums and stores SHA-1 in `server/src/services/asset-media.service.ts:53,168-169,322-324`. | Backup checks the account and checksum in `mobile/lib/infrastructure/repositories/backup.repository.dart:100-110`. Restore checks the phone in `mobile/lib/immich2/server_to_phone/missing_assets.repository.dart:137`. | Preserve the exact comparison for transfers. A different encoding usually has a different checksum. |
| Same | Immich skips stacked, hidden and locked sources, searches by owner, type and maximum distance, and supplies suggested keepers in `server/src/services/duplicate.service.ts:68-79,332-358`. Its tests cover suggestions and disabled detection in `server/src/services/duplicate.service.spec.ts:63,90,106`. | `mobile/lib/immich2/utilities/duplicates.dart:19-24,29-41` uses the server groups and rechecks membership. `mobile/test/medium/immich2/duplicates_test.dart:134,165` protects against changed groups. | Existing server detection already reaches the app. Keep its membership authoritative for server actions. |
| Better for this sync task | Czkawka tests reference-folder deletion in `czkawka_core/src/tools/similar_videos/tests.rs:219` and records cache invalidation when the matching algorithms changed in `CHANGELOG.md:46-48`. | Immich² already checks both destinations by checksum in `mobile/lib/infrastructure/repositories/backup.repository.dart:102` and `mobile/lib/immich2/server_to_phone/missing_assets.repository.dart:137`. Commit a088bbf16 added manual review protections in `mobile/lib/immich2/utilities/duplicates.dart:35-42`. | Indexed phone and account identities suit a two-way backup better than treating the two locations as folders to clean up. Keep newly computed visual signatures separate from existing account records. |
| Same testing approach | `czkawka_core/src/tools/similar_images/tests.rs:34,51,116,151` covers generated images, same-size filtering and empty directories. `czkawka_core/src/tools/similar_videos/tests.rs:90,170` covers empty scans and hard links. | `scripts/check.sh:13` runs Flutter tests. `mobile/test/medium/immich2/duplicates_test.dart:116,147,155` exercises keep-all, rejection and invalid selections. | Add synthetic resize, recompression, video and unrelated-content cases to the Android tests. |

Baseline search across `mobile/lib` and `mobile/android/app/src/main` for similar image, similar video, perceptual, pHash, dHash and Hamming terms supplemented the direct review of `mobile/lib/immich2/utilities/duplicates.dart:19-24`. The limits above apply to this review entry point.

## Decide

Ranked by safety and coverage. Each item targets Review duplicates in Immich². These are engineering decisions for the requested feature. No external code is copied. Krokiet declares GPL-3.0-only in `krokiet/Cargo.toml:8`, the core declares MIT in `czkawka_core/Cargo.toml:8`, and the Immich fork retains AGPL-3.0.

| Rank | Lens and decision | Observed gap or risk | Cost and reason |
| --- | --- | --- | --- |
| 1 | Adapt, take now. Group exact phone copies by content checksum. | Server-only list, `mobile/lib/immich2/utilities/duplicates.dart:20`. | Low. Reuse the index and exclude unknown hashes. |
| 2 | Adapt, take now. Compare phone photo fingerprints by bit differences. | Server-only list, `mobile/lib/immich2/utilities/duplicates.dart:20`. | Medium. Decode reduced images and compare fingerprints. Flag possible matches for inspection. |
| 3 | Transform, take now. Sample several positions with Android video decoding. | Single preview input, `server/src/services/smart-info.service.ts:103`. | Higher. Decode repeated frames on demand and check duration. Avoid importing the desktop video engine. |
| 4 | Transform, reject. Let a visual match suppress a backup or trigger disposal. | No observed need. Exact checks already protect transfers. | High risk of missing an original or discarding a distinct edit. Keep suggestions read-only. |

Adopt unchanged was unnecessary. Server detection is already integrated, and the Android scanner needs platform-specific media access.

## Limits

Source review only. The shallow clone was never built or run. It cannot establish recall, false-positive rates, device cost, coverage of unsupported codecs or performance on large libraries. Server results depend on that server's settings and completed jobs. Local samples cannot establish that two videos have the same audio or every frame in common.
