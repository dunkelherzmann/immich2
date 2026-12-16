import 'dart:async';

import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';

/// Each pass considers a given ID once, even if it failed. Only the current plan
/// is authoritative for membership and visibility between batches.
class AlbumPass {
  final _attempted = <String>{};
  final _stop = Completer<void>();
  bool get stopped => _stop.isCompleted;

  void stop() {
    if (!stopped) {
      _stop.complete();
    }
  }

  List<MissingAsset> next(List<MissingAsset> current, {required bool wifiPhotos, required bool wifiVideos}) {
    if (stopped) {
      return const [];
    }
    final batch = current
        .where((item) {
          if (_attempted.contains(item.id)) {
            return false;
          }
          if (item.type == AssetType.video) {
            return !wifiVideos;
          }
          final needsMotion = item.needsMotion ?? (item.livePhotoVideoId != null);
          return (!wifiPhotos || item.originalOnPhone) && (!wifiVideos || !needsMotion);
        })
        .take(12)
        .toList();
    _attempted.addAll(batch.map((item) => item.id));
    return batch;
  }

  Future<T?> waitFor<T extends Object>(Future<T> task, {Duration limit = const Duration(minutes: 20)}) =>
      Future.any<T?>([task, _stop.future.then<T?>((_) => null)]).timeout(limit, onTimeout: () => null);
}
