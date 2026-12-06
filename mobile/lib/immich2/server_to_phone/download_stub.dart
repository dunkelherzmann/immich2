// Immich²: Server → phone. The download interface the page calls (agreed with the download service's author).
// A stub until immich2/server_to_phone/download.service.dart lands; then this file goes and the page imports that one.
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';

final immich2DownloadServiceProvider = Provider<Immich2DownloadService>((ref) => const Immich2DownloadService());

sealed class Immich2DownloadStart {
  const Immich2DownloadStart();
}

/// Queued on upstream's download transport: upstream's button, Download page and notification show the progress.
class Immich2DownloadStarted extends Immich2DownloadStart {
  /// Completes when every task has ended (saved, failed or cancelled).
  final Future<Immich2DownloadSummary> done;

  const Immich2DownloadStarted(this.done);
}

/// Nothing was queued; the selection stays (SPECIFICATION.md §3.7).
class Immich2NotEnoughSpace extends Immich2DownloadStart {
  final int neededBytes;
  final int freeBytes;

  const Immich2NotEnoughSpace({required this.neededBytes, required this.freeBytes});
}

class Immich2DownloadSummary {
  /// Saved and checked against the server's fingerprint: they leave the list.
  final List<String> savedIds;

  /// The folders they went into (DCIM/Immich2 itself counts as one).
  final int albumCount;

  /// No longer on the server: they leave the list.
  final List<String> goneIds;

  /// Saved, but the file differs from the server's copy: they stay listed.
  final List<String> mismatchedIds;

  /// Failed or cancelled: they stay listed, so selecting them and tapping Download again retries them.
  final List<String> failedIds;

  const Immich2DownloadSummary({
    this.savedIds = const [],
    this.albumCount = 0,
    this.goneIds = const [],
    this.mismatchedIds = const [],
    this.failedIds = const [],
  });
}

class Immich2DownloadService {
  const Immich2DownloadService();

  /// Saves each asset into `DCIM/Immich2/<firstAlbum>` (or `DCIM/Immich2` when it is in no album).
  Future<Immich2DownloadStart> start(List<MissingAsset> assets) =>
      throw UnimplementedError('Server → phone download service not built yet');
}
