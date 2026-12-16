import 'package:flutter/foundation.dart';
import 'package:immich_mobile/immich2/utilities/duplicate_ranking.dart';
import 'package:immich_mobile/immich2/utilities/duplicates.dart';
import 'package:openapi/api.dart';

typedef _Decision = ({String owner, String checksum, bool keep});

Map<String, Map<String, _Decision>> _plan(List<DuplicateResponseDto> groups, bool keepAll) {
  final plan = <String, Map<String, _Decision>>{};
  final seen = <String>{};
  for (final group in groups) {
    final id = group.duplicateId;
    if (id.isEmpty || plan.containsKey(id) || group.assets.length < 2) {
      throw StateError('Invalid duplicate group');
    }
    final decisions = plan[id] = <String, _Decision>{};
    final keep = keepAll ? group.assets.map((a) => a.id).toSet() : suggestedKeepIds(group);
    for (final asset in group.assets) {
      if (asset.id.isEmpty || !seen.add(asset.id) || asset.ownerId.isEmpty || asset.checksum.isEmpty) {
        throw StateError('Invalid or overlapping duplicate assets');
      }
      decisions[asset.id] = (owner: asset.ownerId, checksum: asset.checksum, keep: keep.contains(asset.id));
    }
    if (keep.isEmpty || !decisions.keys.toSet().containsAll(keep)) {
      throw StateError('Missing duplicate keeper');
    }
  }
  return plan;
}

/// Stop on the first failure. The caller must reload before retrying since
/// earlier requests may already have succeeded, even after a timeout.
Future<void> resolveBulk(DuplicateReview review, List<DuplicateResponseDto> groups, {required bool keepAll}) async {
  final pending = _plan(groups, keepAll);
  while (pending.isNotEmpty) {
    final batch = pending.keys.take(100).toList();
    final trash = [
      for (final id in batch)
        for (final asset in pending[id]!.entries)
          if (!asset.value.keep) asset.key,
    ].take(500).toList();
    if (trash.isNotEmpty && !await review.canTrash()) {
      throw StateError('Trash unavailable');
    }
    // Recheck the entire outstanding selection, including the server's keeper
    // suggestions. Groups added since confirmation are never selected.
    final current = _plan(await review.load(), keepAll);
    for (final entry in pending.entries) {
      if (!mapEquals(entry.value, current[entry.key])) {
        throw StateError('Duplicate group changed');
      }
    }
    // resolveDuplicates can put a private keeper in a discarded copy's
    // shared albums. Only trash the confirmed IDs and clear the markers.
    if (trash.isNotEmpty) {
      await review.api.assetsApi.deleteAssets(AssetBulkDeleteDto(ids: trash, force: const Optional.present(false)));
    }
    // A group can span requests. Preserve its keeper and outstanding copies
    // for the next comparison, excluding only confirmed successful discards.
    final discarded = trash.toSet();
    final finished = <String, Map<String, _Decision>>{};
    for (final id in batch) {
      final remaining = pending[id]!..removeWhere((key, _) => discarded.contains(key));
      if (remaining.values.every((asset) => asset.keep)) {
        // The next load cleans singleton groups on the server. Clearing by
        // group ID here could dismiss a new member added during trash.
        if (remaining.length > 1) {
          finished[id] = remaining;
        }
        pending.remove(id);
      }
    }
    if (finished.isNotEmpty) {
      if (trash.isNotEmpty) {
        final survivors = _plan(await review.load(), true);
        for (final entry in finished.entries) {
          if (!mapEquals(entry.value, survivors[entry.key])) {
            throw StateError('Duplicate group changed during trash');
          }
        }
      }
      await review.api.duplicatesApi.deleteDuplicates(BulkIdsDto(ids: finished.keys.toList()));
    }
  }
}
