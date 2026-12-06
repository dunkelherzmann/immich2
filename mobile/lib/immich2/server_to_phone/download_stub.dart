// Immich²: Server → phone. The download interface the page calls, as W1's download.service.dart defines it.
// A stub until immich2/server_to_phone/download.service.dart lands; then this file goes and the page imports that one.
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';

final immich2DownloadServiceProvider = Provider<Immich2DownloadService>((ref) => const Immich2DownloadService());

/// What happened to one item.
enum Immich2DownloadStatus {
  /// Saved and checked against the server's fingerprint: it leaves the list.
  saved,

  /// Saved, but the file differs from the server's copy: it stays listed.
  differs,

  /// Failed after the retries: it stays listed (Download again retries).
  failed,

  /// No longer on the server: it leaves the list.
  gone,

  /// Stopped on upstream's download tile: it stays listed.
  cancelled,
}

class Immich2DownloadResult {
  /// Items saved and checked.
  final int count;

  /// Distinct phone albums the saved items went to; DCIM/Immich2 itself counts as one.
  final int albums;

  /// Every item passed to [Immich2DownloadService.download], by [MissingAsset.id].
  final Map<String, Immich2DownloadStatus> statuses;

  const Immich2DownloadResult({required this.count, required this.albums, required this.statuses});
}

/// Thrown before anything is queued; the selection stays (SPECIFICATION.md §3.7).
class Immich2NotEnoughSpaceException implements Exception {
  final int neededBytes;
  final int freeBytes;

  const Immich2NotEnoughSpaceException({required this.neededBytes, required this.freeBytes});
}

class Immich2DownloadService {
  const Immich2DownloadService();

  /// Throws [Immich2NotEnoughSpaceException] when the phone lacks room for [assets].
  Future<void> checkSpace(List<MissingAsset> assets) async {}

  /// Checks free space, queues every item into `DCIM/Immich2[/<firstAlbum>]` and completes when each has ended.
  Future<Immich2DownloadResult> download(List<MissingAsset> assets) =>
      throw UnimplementedError('Server → phone download service not built yet');
}
