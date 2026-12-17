import 'dart:async';
import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.drift.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/entities/store.entity.dart';
import 'package:immich_mobile/immich2/utilities/media_match.dart';
import 'package:immich_mobile/immich2/utilities/scan_thumbnail.dart';
import 'package:immich_mobile/services/api.service.dart';

/// Include external libraries visible in the owner's timeline.
Future<List<RemoteAssetEntityData>> scanTimeline(Drift db, String owner) =>
    (db.select(db.remoteAssetEntity)..where(
          (a) =>
              a.type.isInValues(const [AssetType.image, AssetType.video]) &
              a.ownerId.equals(owner) &
              a.deletedAt.isNull() &
              a.visibility.equalsValue(AssetVisibility.timeline),
        ))
        .get();

// Immich can use SHA-1 of the path for external originals. Only compare their previews.
String? scanContentHash(RemoteAssetEntityData asset) => asset.libraryId == null ? asset.checksum : null;

class MediaScan {
  MediaScan(this.db, this.api);
  final Drift db;
  final ApiService api;
  final _owner = Store.tryGet(StoreKey.currentUser)?.id;
  final _server = Store.tryGet(StoreKey.serverUrl);
  bool _stopped = false;
  static const _channel = MethodChannel('immich2/fingerprint');
  static const _control = MethodChannel('immich2/fingerprint/control');
  static int _nextId = 0;
  final _job = ++_nextId;

  void cancel() {
    unawaited(_control.invokeMethod<void>('cancel', _job));
    _stopped = true;
    _abort?.call();
  }

  bool get valid =>
      !_stopped &&
      _owner != null &&
      Store.tryGet(StoreKey.currentUser)?.id == _owner &&
      Store.tryGet(StoreKey.serverUrl) == _server &&
      Store.tryGet(StoreKey.accessToken)?.isNotEmpty == true;

  Future<List<ScanItem>> _items(bool remote) async {
    const types = [AssetType.image, AssetType.video];
    final local = await (db.select(db.localAssetEntity)..where((a) => a.type.isInValues(types))).get();
    final List<ScanItem> items = [
      for (final a in local)
        (
          id: a.id,
          name: a.name,
          remote: false,
          video: a.type == AssetType.video,
          duration: a.durationMs,
          width: a.width,
          height: a.height,
          checksum: a.checksum,
          thumb: null,
        ),
    ];
    if (remote && valid) {
      final rows = await scanTimeline(db, _owner!);
      for (final a in rows) {
        items.add((
          id: a.id,
          name: a.name,
          remote: true,
          video: a.type == AssetType.video,
          duration: a.durationMs,
          width: a.width,
          height: a.height,
          checksum: scanContentHash(a),
          thumb: a.thumbHash,
        ));
      }
    }
    return items;
  }

  Future<Uint8List> _thumbnail(String id) async {
    final abort = Completer<void>();
    void stop() {
      if (!abort.isCompleted) {
        abort.complete();
      }
    }

    final timer = Timer(const Duration(seconds: 20), stop);
    // Only the active thumbnail needs an abort listener.
    _abort = stop;
    try {
      return await scanThumbnail(api.apiClient, id, abort.future);
    } finally {
      // Also abort native clients that continue reading after a stream cancellation.
      stop();
      timer.cancel();
      _abort = null;
    }
  }

  void Function()? _abort;

  Future<List<MediaPair>> run(bool remote, void Function(int, int, int) progress) async {
    await _control.invokeMethod<void>('start', _job);
    final items = await _items(remote);
    final matches = MediaMatches();
    var failed = 0;
    var done = 0;
    final clock = Stopwatch()..start();
    progress(0, items.length, 0);
    for (final item in items) {
      if (!valid) {
        break;
      }
      final args = {'job': _job, 'id': item.id, 'video': item.video};
      var error = false;
      var hash = item.checksum;
      try {
        if (!item.remote && (hash == null || hash.isEmpty)) {
          hash = await _channel.invokeMethod<String>('checksum', args);
          error = hash == null;
        }
        if (!valid) {
          break;
        }
        if (matches.needsSample(item, hash)) {
          final input = item.remote ? {'job': _job, 'bytes': await _thumbnail(item.id)} : args;
          if (!valid) {
            break;
          }
          final frames = await _channel.invokeListMethod<Uint8List>('sample', input);
          if (frames == null ||
              frames.length != (item.video && !item.remote ? 4 : 1) ||
              frames.any((f) => f.length != 256)) {
            error = true;
          } else {
            matches.index(item, frames);
          }
        }
      } on Exception {
        error = true;
      }
      if (error) {
        matches.sampleFailed(hash);
        failed++;
      }
      done++;
      if (clock.elapsedMilliseconds >= 150 || done == items.length) {
        progress(done, items.length, failed);
        clock.reset();
        await Future<void>.delayed(Duration.zero);
      }
    }
    return matches.pairs;
  }
}
