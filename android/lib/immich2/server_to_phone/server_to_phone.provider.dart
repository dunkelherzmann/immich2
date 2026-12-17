// Immich²: Server → phone. The page's state: the scan (SPECIFICATION.md §3.3), its result and the warnings (§3.7).
// Shared by the Settings page and the Preview list; it lives while either is open, and leaving cancels a running scan.
import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/enums.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/download.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/hash_all.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_assets.repository.dart';
import 'package:immich_mobile/immich2/server_to_phone/settings.dart';
import 'package:immich_mobile/providers/background_sync.provider.dart';
import 'package:immich_mobile/providers/gallery_permission.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:logging/logging.dart';

enum ScanPhase { idle, syncing, readingGallery, fingerprinting }

enum ScanOutcome { done, cancelled, serverUnreachable, noFullAccess, failed }

class ServerToPhoneState {
  final bool loaded;
  final bool includeArchived;
  final ScanPhase phase;
  final int hashProcessed;
  final int hashTotal;

  /// Null until a scan (this one or a remembered one) has a result.
  final List<MissingAsset>? missing;

  /// The same assets as upstream's RemoteAsset, for upstream's Timeline, newest first.
  final List<RemoteAsset> remote;
  final DateTime? scannedAt;

  /// Phone photos the phone lists but couldn't read in the last scan.
  final int unreadable;

  /// Phone photos still without a fingerprint (the scan was cancelled while fingerprinting).
  final int unhashed;

  /// The phone allows access to selected photos only (or none): the scan doesn't start.
  final bool needsFullAccess;

  /// The last scan couldn't reach the server: the button reads Retry.
  final bool lastScanFailed;

  const ServerToPhoneState({
    this.loaded = false,
    this.includeArchived = false,
    this.phase = ScanPhase.idle,
    this.hashProcessed = 0,
    this.hashTotal = 0,
    this.missing,
    this.remote = const [],
    this.scannedAt,
    this.unreadable = 0,
    this.unhashed = 0,
    this.needsFullAccess = false,
    this.lastScanFailed = false,
  });

  bool get isScanning => phase != ScanPhase.idle;
  bool get hasResult => missing != null;

  /// The page shows the result only while the last scan worked; after a failed one it is kept (shown again once a scan
  /// works) and the Scan step offers Retry (spec §3.7, mockup frame 14).
  bool get showsResult => hasResult && !lastScanFailed;
  int get totalBytes => missing?.fold<int>(0, (sum, a) => sum + (a.fileSize ?? 0)) ?? 0;

  ServerToPhoneState copyWith({
    bool? loaded,
    bool? includeArchived,
    ScanPhase? phase,
    int? hashProcessed,
    int? hashTotal,
    List<MissingAsset>? missing,
    List<RemoteAsset>? remote,
    DateTime? scannedAt,
    int? unreadable,
    int? unhashed,
    bool? needsFullAccess,
    bool? lastScanFailed,
  }) => ServerToPhoneState(
    loaded: loaded ?? this.loaded,
    includeArchived: includeArchived ?? this.includeArchived,
    phase: phase ?? this.phase,
    hashProcessed: hashProcessed ?? this.hashProcessed,
    hashTotal: hashTotal ?? this.hashTotal,
    missing: missing ?? this.missing,
    remote: remote ?? this.remote,
    scannedAt: scannedAt ?? this.scannedAt,
    unreadable: unreadable ?? this.unreadable,
    unhashed: unhashed ?? this.unhashed,
    needsFullAccess: needsFullAccess ?? this.needsFullAccess,
    lastScanFailed: lastScanFailed ?? this.lastScanFailed,
  );
}

final immich2ServerToPhoneProvider = NotifierProvider.autoDispose<ServerToPhoneNotifier, ServerToPhoneState>(
  ServerToPhoneNotifier.new,
);

class ServerToPhoneNotifier extends AutoDisposeNotifier<ServerToPhoneState> {
  final _log = Logger('Immich2ServerToPhone');
  StreamSubscription<HashAllProgress>? _hashSubscription;
  Completer<bool>? _hashDone;
  bool _cancelRequested = false;
  bool _busy = false;
  int _hashFailed = 0;
  bool _disposed = false;

  @override
  ServerToPhoneState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      unawaited(_hashSubscription?.cancel());
      _hashSubscription = null;
    });
    unawaited(_restore());
    return const ServerToPhoneState();
  }

  Immich2ServerToPhoneSettings get _settings => ref.read(immich2ServerToPhoneSettingsProvider);

  /// Brings back Include archived and the last result (read again from the app's database, no network).
  Future<void> _restore() async {
    try {
      final includeArchived = await _settings.includeArchived();
      final scannedAt = await _settings.lastScanAt();
      if (_disposed) {
        return;
      }
      // With access cut to selected photos since the last scan, upstream's local sync no longer sees the rest of the
      // gallery, so the old result read again would list photos that are on the phone: ask for access instead.
      final status = await ref.read(galleryPermissionNotifier.notifier).getGalleryPermissionStatus();
      if (_disposed) {
        return;
      }
      final limited = status == DevicePermissionStatus.limited;
      state = state.copyWith(loaded: true, includeArchived: includeArchived, needsFullAccess: limited);
      if (scannedAt != null && !limited) {
        final withoutFingerprint = await ref.read(immich2MissingAssetsRepositoryProvider).countUnhashedLocal();
        final unreadable = (await _settings.lastUnreadable()).clamp(0, withoutFingerprint);
        await _loadResult(scannedAt: scannedAt, unreadable: unreadable, unhashed: withoutFingerprint - unreadable);
      }
    } catch (e, s) {
      _log.warning('Could not restore the last result', e, s);
      if (!_disposed) {
        state = state.copyWith(loaded: true);
      }
    }
  }

  Future<void> setIncludeArchived(bool value) async {
    state = state.copyWith(includeArchived: value);
    await _settings.setIncludeArchived(value);
  }

  /// Asks Android for access to all photos and videos (upstream's request).
  Future<void> grantPermission() async {
    final status = await ref.read(galleryPermissionNotifier.notifier).requestGalleryPermission();
    if (!_disposed) {
      state = state.copyWith(needsFullAccess: status != DevicePermissionStatus.granted);
    }
  }

  Future<ScanOutcome> scan() async {
    if (_busy) {
      return ScanOutcome.cancelled;
    }
    _busy = true;
    try {
      return await _scan();
    } finally {
      _busy = false;
    }
  }

  Future<ScanOutcome> _scan() async {
    _cancelRequested = false;
    _hashFailed = 0;

    final permissions = ref.read(galleryPermissionNotifier.notifier);
    var status = await permissions.getGalleryPermissionStatus();
    if (status == DevicePermissionStatus.denied) {
      status = await permissions.requestGalleryPermission();
    }
    if (_disposed) {
      return ScanOutcome.cancelled;
    }
    if (status != DevicePermissionStatus.granted) {
      state = state.copyWith(needsFullAccess: true);
      return ScanOutcome.noFullAccess;
    }
    state = state.copyWith(needsFullAccess: false, phase: ScanPhase.syncing, hashProcessed: 0, hashTotal: 0);

    try {
      final sync = ref.read(backgroundSyncProvider);
      final reached = await sync.syncRemote();
      if (_stopped) {
        return ScanOutcome.cancelled;
      }
      if (!reached) {
        state = state.copyWith(phase: ScanPhase.idle, lastScanFailed: true);
        return ScanOutcome.serverUnreachable;
      }

      state = state.copyWith(phase: ScanPhase.readingGallery);
      await sync.syncLocal();
      if (_stopped) {
        return ScanOutcome.cancelled;
      }

      state = state.copyWith(phase: ScanPhase.fingerprinting);
      final finished = await _fingerprint();
      if (_disposed) {
        return ScanOutcome.cancelled;
      }

      final unhashed = await ref.read(immich2MissingAssetsRepositoryProvider).countUnhashedLocal();
      final unreadable = finished ? unhashed : _hashFailed;
      final now = DateTime.now();
      await _loadResult(
        scannedAt: now,
        unreadable: unreadable,
        unhashed: finished ? 0 : (unhashed - _hashFailed).clamp(0, unhashed),
      );
      await _settings.setLastUnreadable(unreadable);
      await _settings.setLastScanAt(now);
      if (!_disposed) {
        state = state.copyWith(phase: ScanPhase.idle, lastScanFailed: false);
      }
      return finished ? ScanOutcome.done : ScanOutcome.cancelled;
    } catch (e, s) {
      _log.severe('Scan failed', e, s);
      if (!_disposed) {
        state = state.copyWith(phase: ScanPhase.idle);
      }
      return ScanOutcome.failed;
    }
  }

  bool get _stopped {
    if (_disposed) {
      return true;
    }
    if (_cancelRequested) {
      state = state.copyWith(phase: ScanPhase.idle);
      return true;
    }
    return false;
  }

  /// True when every phone photo was tried; false when cancelled (by the user or the system).
  Future<bool> _fingerprint() {
    final done = _hashDone = Completer<bool>();
    _hashSubscription = ref
        .read(immich2HashAllServiceProvider)
        .hashAll()
        .listen(
          (progress) {
            if (!_disposed) {
              state = state.copyWith(hashProcessed: progress.processed, hashTotal: progress.total);
            }
            _hashFailed = progress.failed;
            if (progress.isDone && !done.isCompleted) {
              done.complete(true);
            }
          },
          onError: (Object e, StackTrace s) {
            if (!done.isCompleted) {
              done.completeError(e, s);
            }
          },
          onDone: () {
            if (!done.isCompleted) {
              done.complete(false);
            }
          },
          cancelOnError: true,
        );
    return done.future.whenComplete(() {
      _hashSubscription = null;
      _hashDone = null;
    });
  }

  /// Cancel: before fingerprinting nothing changes; while fingerprinting the result is shown with what was hashed.
  Future<void> cancel() async {
    _cancelRequested = true;
    final subscription = _hashSubscription;
    final done = _hashDone;
    if (subscription != null && done != null) {
      await subscription.cancel();
      if (!done.isCompleted) {
        done.complete(false);
      }
    } else if (state.isScanning) {
      state = state.copyWith(phase: ScanPhase.idle);
    }
  }

  /// After a download: the saved ones and the ones gone from the server leave the list.
  void removeFromList(Iterable<String> ids) {
    final gone = ids.toSet();
    final missing = state.missing;
    if (gone.isEmpty || missing == null) {
      return;
    }
    state = state.copyWith(
      missing: missing.where((a) => !gone.contains(a.id)).toList(growable: false),
      remote: state.remote.where((a) => !gone.contains(a.id)).toList(growable: false),
    );
  }

  Future<void> checkSpace(List<MissingAsset> assets) => ref.read(immich2DownloadServiceProvider).checkSpace(assets);

  Future<Immich2DownloadResult> download(List<MissingAsset> assets) =>
      ref.read(immich2DownloadServiceProvider).download(assets);

  Future<void> _loadResult({required DateTime scannedAt, required int unreadable, required int unhashed}) async {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null || _disposed) {
      return;
    }
    final missing = await ref
        .read(immich2MissingAssetsRepositoryProvider)
        .getMissing(userId, includeArchived: state.includeArchived);
    final remote = await _remoteAssets(missing.map((a) => a.id).toList(growable: false));
    if (_disposed) {
      return;
    }
    state = state.copyWith(
      missing: missing,
      remote: remote,
      scannedAt: scannedAt,
      unreadable: unreadable,
      unhashed: unhashed,
    );
  }

  /// Upstream's RemoteAsset for each id, in the same order (for upstream's Timeline and viewer).
  Future<List<RemoteAsset>> _remoteAssets(List<String> ids) async {
    final Drift db = ref.read(driftProvider);
    final byId = <String, RemoteAsset>{};
    const chunk = 500;
    for (var start = 0; start < ids.length; start += chunk) {
      final part = ids.sublist(start, start + chunk > ids.length ? ids.length : start + chunk);
      final rows = await (db.select(db.remoteAssetEntity)..where((r) => r.id.isIn(part))).get();
      for (final row in rows) {
        byId[row.id] = row.toDto();
      }
    }
    return [for (final id in ids) ?byId[id]];
  }
}
