// Immich²: Server → phone. Fingerprints every photo and video on the phone that has no checksum yet, in every
// device album, not only the backup ones (docs/design/two-way-sync.md §3 step 2, SPECIFICATION.md §3.3).
//
// Upstream's HashService hashes only the albums selected for backup; a phone photo in any other album would then look
// "missing" and be downloaded twice. This uses the same native hasher and updates only unchanged rows, so the checksums are the ones backup uses. It never touches backupSelection.
import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/constants.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/local/asset.drift.dart';
import 'package:immich_mobile/platform/native_sync_api.g.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/infrastructure/platform.provider.dart';
import 'package:logging/logging.dart';

const String _kHashCancelledCode = "HASH_CANCELLED";

final immich2HashAllServiceProvider = Provider<Immich2HashAllService>(
  (ref) => Immich2HashAllService(db: ref.watch(driftProvider), nativeSyncApi: ref.watch(nativeSyncApiProvider)),
);

class HashAllProgress {
  /// Phone photos that had no checksum when this run started.
  final int total;

  /// How many of them were tried so far.
  final int processed;

  /// How many of those the phone lists but couldn't read; they keep no checksum and are tried again next time.
  final int failed;

  const HashAllProgress({required this.total, required this.processed, required this.failed});

  bool get isDone => processed >= total;

  @override
  bool operator ==(Object other) =>
      other is HashAllProgress && other.total == total && other.processed == processed && other.failed == failed;

  @override
  int get hashCode => Object.hash(total, processed, failed);

  @override
  String toString() => 'HashAllProgress($processed/$total, failed: $failed)';
}

class Immich2HashAllService {
  final Drift _db;
  final NativeSyncApi _nativeSyncApi;
  final int _batchSize;
  final _log = Logger('Immich2HashAllService');

  Immich2HashAllService({required this._db, required this._nativeSyncApi, int? batchSize})
    : _batchSize = batchSize ?? kBatchHashFileLimit;

  /// Hashes every local asset with no checksum, in batches, newest first.
  ///
  /// Emits `processed: 0` first, then one event after each batch; the last one has [HashAllProgress.isDone].
  /// Cancelling the subscription stops it (and the native hasher); what was hashed stays saved. If the system stops
  /// the native hasher (another cancel), the stream closes without an `isDone` event: `countUnhashedLocal()` says what
  /// is left. Any other native error ends the stream with that error.
  Stream<HashAllProgress> hashAll() {
    var cancelled = false;
    var finished = false;
    late final StreamController<HashAllProgress> controller;
    controller = StreamController<HashAllProgress>(
      onListen: () => unawaited(
        _run(controller, () => cancelled, () => finished = true).whenComplete(() {
          finished = true;
          unawaited(controller.close());
        }),
      ),
      onCancel: () async {
        if (finished || cancelled) {
          return;
        }
        cancelled = true;
        await _nativeSyncApi.cancelHashing().catchError((Object e) => _log.warning('cancelHashing failed', e));
      },
    );
    return controller.stream;
  }

  /// [markFinished] runs before the last event, so a listener that cancels on it doesn't stop the native hasher.
  Future<void> _run(
    StreamController<HashAllProgress> out,
    bool Function() isCancelled,
    void Function() markFinished,
  ) async {
    try {
      final versions = await _unhashedVersions();
      final ids = versions.keys.toList();
      var processed = 0;
      var failed = 0;
      if (ids.isEmpty) {
        markFinished();
      }
      out.add(HashAllProgress(total: ids.length, processed: 0, failed: 0));
      await Future<void>.delayed(Duration.zero);

      for (var start = 0; start < ids.length; start += _batchSize) {
        if (isCancelled()) {
          return;
        }
        final batch = ids.sublist(start, start + _batchSize > ids.length ? ids.length : start + _batchSize);
        // No network: a file only in cloud storage isn't on the phone, and counts as unreadable (spec §3.7).
        final results = await _nativeSyncApi.hashAssets(batch, allowNetworkAccess: false);

        final hashed = <String, String>{};
        for (final result in results) {
          final hash = result.hash;
          if (hash != null) {
            hashed[result.assetId] = hash;
          } else {
            failed++;
            _log.warning('Could not hash local asset ${result.assetId}: ${result.error ?? "unknown"}');
          }
        }
        // Saved even when cancelled meanwhile: these files are hashed already.
        await writeCurrentHashes(_db, versions, hashed);
        processed += batch.length;

        if (isCancelled()) {
          return;
        }
        if (processed >= ids.length) {
          markFinished();
        }
        out.add(HashAllProgress(total: ids.length, processed: processed, failed: failed));
        // Let the listener see it (and cancel) before the next batch starts.
        await Future<void>.delayed(Duration.zero);
      }
    } on PlatformException catch (e, s) {
      if (e.code == _kHashCancelledCode) {
        _log.warning('Hashing cancelled by the platform');
        return;
      }
      if (!isCancelled()) {
        out.addError(e, s);
      }
    } catch (e, s) {
      if (!isCancelled()) {
        out.addError(e, s);
      }
    }
  }

  Future<Map<String, DateTime>> _unhashedVersions() async {
    final lae = _db.localAssetEntity;
    final query = _db.selectOnly(lae)
      ..addColumns([lae.id, lae.updatedAt])
      ..where(lae.checksum.isNull())
      ..orderBy([OrderingTerm.desc(lae.createdAt), OrderingTerm.asc(lae.id)]);
    return {for (final row in await query.get()) row.read(lae.id)!: row.read(lae.updatedAt)!};
  }
}

/// A concurrent local sync can index an edit while native hashing is in progress.
Future<void> writeCurrentHashes(Drift db, Map<String, DateTime> versions, Map<String, String> hashes) =>
    db.batch((batch) {
      for (final entry in hashes.entries) {
        final version = versions[entry.key];
        if (version != null) {
          batch.update(
            db.localAssetEntity,
            LocalAssetEntityCompanion(checksum: Value(entry.value)),
            where: (e) => e.id.equals(entry.key) & e.updatedAt.equals(version) & e.checksum.isNull(),
          );
        }
      }
    });
