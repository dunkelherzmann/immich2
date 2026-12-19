// Immich²: Server → phone. Downloads the chosen missing photos and videos into the phone's gallery
// (SPECIFICATION.md §3.5, docs/design/two-way-sync.md §4-5).
//
// Each item is fetched on upstream's transport (background_downloader, as upstream's own "Download"), in its own task
// group, with upstream's notification and upstream's download page showing the progress. The original file
// (edited=false) is saved through photo_manager into MediaStore under DCIM/<first server album> (DCIM
// itself for an item in no album) with its taken date, then fingerprinted with upstream's native hasher and checked
// against the server's checksum. Nothing here touches backup or upload: the copies match the server's checksums, so
// backup skips them (design §6).
// ignore_for_file: avoid_slow_async_io
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/enums.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/app/settings.drift.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/entities/store.entity.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/server_to_phone/download_paths.dart';
import 'package:immich_mobile/immich2/server_to_phone/hash_all.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_assets.repository.dart';
import 'package:immich_mobile/platform/native_sync_api.g.dart';
import 'package:immich_mobile/providers/background_sync.provider.dart';
import 'package:immich_mobile/providers/gallery_permission.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/infrastructure/platform.provider.dart';
import 'package:immich_mobile/services/api.service.dart';
import 'package:immich_mobile/services/download.service.dart';
import 'package:immich_mobile/utils/image_url_builder.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart' hide AssetType;
import 'package:uuid/uuid.dart';

/// background_downloader task group of Server → phone downloads.
const String kImmich2DownloadGroup = 'immich2_server_to_phone';

/// Network failures are retried this many times ("Waiting to retry") before "Download failed".
const int kImmich2DownloadRetries = 3;

/// A fingerprint cancelled by another caller of upstream's hasher is asked for again this many times.
const int kImmich2HashRetries = 5;

Future<bool> coversGallery(Ref ref) async {
  final db = ref.read(driftProvider);
  final native = ref.read(nativeSyncApiProvider);
  final local = db.localAssetEntity;
  final indexed = (await (db.selectOnly(local)..addColumns([local.id])).map((row) => row.read(local.id)).get()).toSet();
  for (final album in await native.getAlbums()) {
    final ids = await native.getAssetIdsForAlbum(album.id);
    if (ids.length != album.assetCount || !indexed.containsAll(ids)) {
      return false;
    }
  }
  return true;
}

final immich2DownloadServiceProvider = Provider<Immich2DownloadService>((ref) {
  final service = Immich2DownloadService(
    db: ref.watch(driftProvider),
    nativeSyncApi: ref.watch(nativeSyncApiProvider),
    transport: Immich2BackgroundDownloaderTransport(),
    saver: const Immich2PhotoManagerSaver(),
    localSync: () => ref.read(backgroundSyncProvider).syncLocal(),
    // currentUserProvider retains its previous value when the store is cleared on logout.
    ownerId: () =>
        Store.tryGet(StoreKey.accessToken)?.isNotEmpty == true ? Store.tryGet(StoreKey.currentUser)?.id : null,
    // The login URL stays fixed when Wi-Fi switching changes the active endpoint.
    serverEndpoint: () => Store.tryGet(StoreKey.serverUrl),
    refreshGallery: () async {
      final permission = await ref.read(galleryPermissionNotifier.notifier).getGalleryPermissionStatus();
      if (permission != DevicePermissionStatus.granted) {
        return false;
      }
      await ref.read(backgroundSyncProvider).syncLocal();
      await ref.read(immich2HashAllServiceProvider).hashAll().drain<void>();
      return coversGallery(ref);
    },
    freeBytes: immich2FreeBytes,
    // Upstream's download page (downloadStateProvider) listens to these on upstream's DownloadService.
    onStatus: (update) => ref.read(downloadServiceProvider).onImageDownloadStatus?.call(update),
    onProgress: (update) => ref.read(downloadServiceProvider).onTaskProgress?.call(update),
  );
  unawaited(service.ready);
  return service;
});

/// What happened to one item.
enum Immich2DownloadStatus {
  /// In DCIM[/<album>] with its taken date, and its fingerprint matches the server's: it leaves the list.
  saved,

  /// The temporary bytes failed verification. Nothing reached MediaStore.
  differs,

  /// MediaStore kept the copy, but its fingerprint could not be verified. Requires manual intervention.
  savedMismatch,

  /// Network or server error after the retries, or the phone refused the file: it stays listed (Download again retries).
  failed,

  /// The server no longer has it (404): it leaves the list.
  gone,

  /// Stopped with ✕ on upstream's task tile: it stays listed; what was already saved stays.
  cancelled,
}

class Immich2DownloadResult {
  /// Items saved and checked: "{count} downloaded to DCIM, in {albums} albums".
  final int count;

  /// Distinct phone albums the saved items went to; DCIM itself counts as one.
  final int albums;

  /// Every item passed to [Immich2DownloadService.download], by [MissingAsset.id].
  final Map<String, Immich2DownloadStatus> statuses;

  const Immich2DownloadResult({required this.count, required this.albums, required this.statuses});

  @override
  String toString() => 'Immich2DownloadResult(count: $count, albums: $albums, statuses: $statuses)';
}

/// Thrown by [Immich2DownloadService.download] before anything is queued.
class Immich2NotEnoughSpaceException implements Exception {
  final int neededBytes;
  final int freeBytes;

  const Immich2NotEnoughSpaceException({required this.neededBytes, required this.freeBytes});

  @override
  String toString() => 'Immich2NotEnoughSpaceException(needed: $neededBytes, free: $freeBytes)';
}

/// The download transport: upstream's background_downloader, behind a seam for tests.
abstract class Immich2DownloadTransport {
  void listen({
    required void Function(TaskStatusUpdate) onStatus,
    required void Function(TaskProgressUpdate) onProgress,
  });

  Future<List<bool>> enqueueAll(List<DownloadTask> tasks);

  /// Tasks of [kImmich2DownloadGroup] that finished downloading but were not saved yet (the app was closed).
  Future<List<Task>> completedTasks();

  Future<List<Task>> activeTasks();

  Future<void> deleteRecords(List<String> taskIds);

  Future<String> temporaryRoot();
}

class Immich2BackgroundDownloaderTransport implements Immich2DownloadTransport {
  static final _downloader = FileDownloader();

  @override
  void listen({
    required void Function(TaskStatusUpdate) onStatus,
    required void Function(TaskProgressUpdate) onProgress,
  }) {
    final t = StaticTranslations.instance;
    // Upstream's notification, as for its own downloads (utils/bootstrap.dart).
    _downloader.configureNotificationForGroup(
      kImmich2DownloadGroup,
      running: TaskNotification(t.downloading_media, '${t.file_name_text}: {filename}'),
      complete: TaskNotification(t.download_finished, '${t.file_name_text}: {filename}'),
      progressBar: true,
    );
    _downloader.registerCallbacks(
      group: kImmich2DownloadGroup,
      taskStatusCallback: onStatus,
      taskProgressCallback: onProgress,
    );
  }

  @override
  Future<List<bool>> enqueueAll(List<DownloadTask> tasks) => _downloader.enqueueAll(tasks);

  @override
  Future<List<Task>> activeTasks() => _downloader.allTasks(group: kImmich2DownloadGroup);

  @override
  Future<List<Task>> completedTasks() async {
    final records = await _downloader.database.allRecordsWithStatus(TaskStatus.complete, group: kImmich2DownloadGroup);
    return records.map((record) => record.task).toList();
  }

  @override
  Future<void> deleteRecords(List<String> taskIds) => _downloader.database.deleteRecordsWithIds(taskIds);

  @override
  Future<String> temporaryRoot() => Task.baseDirectoryPath(BaseDirectory.temporary);
}

/// Saves a downloaded file into MediaStore; returns the new MediaStore id, or null when the phone refused it.
abstract class Immich2MediaSaver {
  Future<String?> save({
    required String filePath,
    required String title,
    required String relativePath,
    required DateTime takenAt,
    required bool isVideo,
  });
}

class Immich2PhotoManagerSaver implements Immich2MediaSaver {
  const Immich2PhotoManagerSaver();

  @override
  Future<String?> save({
    required String filePath,
    required String title,
    required String relativePath,
    required DateTime takenAt,
    required bool isVideo,
  }) async {
    // The gallery sorts the copy by its taken date: the file's own (EXIF or video) date, else the modified date
    // [_keepTakenDate] sets. Below Android 10 MediaStore takes no relative path: the file lands where photo_manager
    // puts it, as upstream's.
    final entity = isVideo
        ? await PhotoManager.editor.saveVideo(
            File(filePath),
            title: title,
            relativePath: relativePath,
            creationDate: takenAt,
          )
        : await PhotoManager.editor.saveImageWithPath(
            filePath,
            title: title,
            relativePath: relativePath,
            creationDate: takenAt,
          );
    if (Platform.isAndroid && !await _keepTakenDate(entity.id, isVideo, takenAt)) {
      Logger('Immich2PhotoManagerSaver').warning('Could not keep the taken date of ${entity.id} ($title)');
    }
    return entity.id;
  }

  static const _mediaStore = MethodChannel('immich2/media_store');

  /// MediaProvider's scan wipes the date put in at insert for a photo without an EXIF date: the native side sets the
  /// file's modified date to the taken date, which galleries and upstream's local sync use then (Immich2MediaStore.kt).
  static Future<bool> _keepTakenDate(String id, bool isVideo, DateTime takenAt) async {
    try {
      return await _mediaStore.invokeMethod<bool>('keepTakenDate', {
            'id': id,
            'isVideo': isVideo,
            'takenAtMs': takenAt.millisecondsSinceEpoch,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

/// Free bytes on the phone's shared storage, or null when it can't be read (then nothing is refused for space).
Future<int?> immich2FreeBytes() async {
  if (!Platform.isAndroid) {
    return null;
  }
  try {
    final result = await Process.run('df', ['-k', '/storage/emulated/0']);
    final lines = (result.stdout as String).trim().split('\n');
    if (result.exitCode != 0 || lines.length < 2) {
      return null;
    }
    // Filesystem 1K-blocks Used Available Use% Mounted on
    final columns = lines.last.trim().split(RegExp(r'\s+'));
    final available = columns.length >= 4 ? int.tryParse(columns[3]) : null;
    return available == null ? null : available * 1024;
  } catch (_) {
    return null;
  }
}

enum _Part { main, motion }

/// What a queued task carries (in background_downloader's metaData, so it survives the app being closed).
class _TaskMeta {
  final String? account;
  final String itemId;
  final _Part part;
  final String? checksum;
  final String relativePath;
  final DateTime takenAt;
  final bool isVideo;
  final bool automatic;

  const _TaskMeta({
    required this.account,
    required this.itemId,
    required this.part,
    required this.checksum,
    required this.relativePath,
    required this.takenAt,
    required this.isVideo,
    required this.automatic,
  });

  String toJson() => json.encode({
    'immich2': 1,
    'account': account,
    'item': itemId,
    'part': part.name,
    'checksum': checksum,
    'path': relativePath,
    'taken': takenAt.toUtc().millisecondsSinceEpoch,
    'video': isVideo,
    'automatic': automatic,
  });

  static _TaskMeta? fromJson(String raw) {
    try {
      final map = json.decode(raw) as Map<String, dynamic>;
      if (map['immich2'] != 1) {
        return null;
      }
      return _TaskMeta(
        account: map['account'] as String?,
        itemId: map['item'] as String,
        part: _Part.values.byName(map['part'] as String),
        checksum: map['checksum'] as String?,
        relativePath: map['path'] as String,
        takenAt: DateTime.fromMillisecondsSinceEpoch(map['taken'] as int, isUtc: true),
        isVideo: map['video'] as bool,
        automatic: map['automatic'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

/// A saved file: its MediaStore id and the fingerprint the phone computed for it.
class _Saved {
  final String localId;
  final String? hash;

  const _Saved(this.localId, this.hash);
}

class _Batch {
  final Map<String, String> relativePaths; // item id → relative path
  final Map<String, Map<_Part, Immich2DownloadStatus>> parts = {};
  final Map<String, Set<_Part>> expected = {};
  // A motion original can belong to several stills. Fan the transfer result out to all of them.
  final Map<String, List<(String, _Part)>> pendingTasks = {};
  final Set<String> published = {};
  final List<Future<void>> work = [];
  final Map<String, String> hashes = {}; // MediaStore id → fingerprint at publication
  final completer = Completer<Immich2DownloadResult>();

  _Batch(this.relativePaths);
}

class Immich2DownloadService {
  final Drift _db;
  final NativeSyncApi _nativeSyncApi;
  final Immich2DownloadTransport _transport;
  final Immich2MediaSaver _saver;
  final Future<void> Function() _localSync;
  final String? Function() _ownerId;
  final String? Function() _serverEndpoint;

  // Persist neither credentials nor the server address in the identity marker.
  String? _account() {
    final owner = _ownerId();
    final server = _serverEndpoint();
    if (owner == null || owner.isEmpty || server == null || server.isEmpty) {
      return null;
    }
    return sha256.convert(utf8.encode(jsonEncode([server, owner]))).toString();
  }

  final Future<bool> Function() _refreshGallery;
  final Future<int?> Function() _freeBytes;
  final void Function(TaskStatusUpdate)? _onStatus;
  final void Function(TaskProgressUpdate)? _onProgress;
  final String Function(String remoteId) _originalUrl;
  final Map<String, String> Function() _headers;
  final _log = Logger('Immich2DownloadService');

  /// Task id → the batches waiting for it (a second Download of an item still in flight waits for the same task).
  final Map<String, List<_Batch>> _inFlight = {};
  final Map<String, String> _taskByChecksum = {};
  final Map<String, String> _checksumByTask = {};
  final Map<String, Future<(Immich2DownloadStatus, _Saved?)>> _publishing = {};

  /// Task ids whose file is being saved now, so a status update and [recoverLeftovers] never save one twice.
  final Set<String> _saving = {};
  final Set<String> _awaitingIndex = {};
  // A verified original awaiting a complete gallery scan still belongs to the native queue.
  final _deferred = <String, String>{};
  bool get hasDeferredDownloads => _deferred.isNotEmpty;
  Future<void>? _recovery;
  Future<void> get ready => recoverLeftovers();

  // Completions still being saved. A legacy task has no batch, so no download's result waits for its work.
  int _completing = 0;
  Completer<void>? _quiet;

  /// Completes once no finished transfer is still being saved and reported through `onStatus`.
  @visibleForTesting
  Future<void> get idle => _completing == 0 ? Future.value() : (_quiet ??= Completer<void>()).future;

  // A gallery scan during another save can see an unindexed file. It can also cancel the
  // native hasher verifying that save. Serialize publication, leaving native transfers parallel.
  Future<void> _galleryTail = Future.value();

  Immich2DownloadService({
    required this._db,
    required this._nativeSyncApi,
    required this._transport,
    required this._saver,
    required this._localSync,
    required this._ownerId,
    required this._serverEndpoint,
    required this._refreshGallery,
    required this._freeBytes,
    this._onStatus,
    this._onProgress,
    String Function(String remoteId)? originalUrl,
    Map<String, String> Function()? headers,
  }) : _originalUrl = originalUrl ?? ((id) => getOriginalUrlForRemoteId(id, edited: false)),
       _headers = headers ?? ApiService.getRequestHeaders {
    _transport.listen(onStatus: _handleStatus, onProgress: (update) => _onProgress?.call(update));
  }

  static String _taskId(String itemId, _Part part) =>
      part == _Part.main ? 'immich2_$itemId' : 'immich2_${itemId}_motion';

  // Release a timed-out waiter without cancelling work owned by the native queue.
  // Active native IDs still block re-enqueue. Recover completed files before a retry.
  void markInterrupted(Iterable<MissingAsset> items) {
    for (final item in items) {
      for (final part in _Part.values) {
        final id = _taskId(item.id, part);
        if (!_saving.contains(id)) {
          _end(id, Immich2DownloadStatus.failed);
        }
      }
    }
  }

  static String _mismatchKey(String checksum) => 'immich2SavedMismatch:$checksum';

  Future<Set<String>> _blocked(Iterable<String> hashes) async {
    final table = _db.settingsEntity;
    final keys = hashes.map(_mismatchKey);
    return (await (_db.select(table)..where((r) => r.key.isIn(keys))).get()).map((r) => r.key).toSet();
  }

  /// Checks free space first ([Immich2NotEnoughSpaceException], nothing queued), then queues every item and completes
  /// when each has ended. By then upstream's local sync has run and the new files carry their fingerprints, so a fresh
  /// `getMissing()` no longer lists the saved ones.
  Future<Immich2DownloadResult> download(
    List<MissingAsset> assets, {
    bool wifiPhotos = false,
    bool wifiVideos = false,
    bool automatic = false,
    bool Function()? stopped,
  }) async {
    final items = {for (final asset in assets) asset.id: asset}.values.toList();
    if (items.isEmpty) {
      return const Immich2DownloadResult(count: 0, albums: 0, statuses: {});
    }

    final account = _account();
    await ready;
    await checkSpace(items);

    final folders = immich2AlbumFolders(await _allAlbums());
    final motions = await _motionParts(items);
    Immich2DownloadResult cancelled() => Immich2DownloadResult(
      count: 0,
      albums: 0,
      statuses: {for (final item in items) item.id: Immich2DownloadStatus.cancelled},
    );

    final nativeTasks = await _transport.activeTasks();
    final active = {for (final task in nativeTasks) task.taskId};
    // Two different stills can point at the same motion video under different native IDs.
    final activeChecksums = {for (final task in nativeTasks) _TaskMeta.fromJson(task.metaData)?.checksum};
    if (account == null || account != _account() || stopped?.call() == true) {
      return cancelled();
    }
    final hashes = [...items.map((a) => a.checksum), ...motions.values.map((m) => m.checksum)];
    final blocked = automatic ? await _blocked(hashes) : const <String>{};
    final present = await _onPhone(hashes);
    // Last await before registration and submission. A stopped batch must leave no waiters.
    if (account != _account() || stopped?.call() == true) {
      return cancelled();
    }
    final batch = _Batch({for (final item in items) item.id: immich2RelativePath(item.firstAlbum?.id, folders)});
    final headers = _headers();
    final tasks = <DownloadTask>[];

    try {
      for (final item in items) {
        final relativePath = batch.relativePaths[item.id]!;
        final itemParts = <_Part>{_Part.main};
        final motion = _hasSeparateMotion(item) ? motions[item.livePhotoVideoId] : null;
        if (motion != null) {
          itemParts.add(_Part.motion);
        }
        batch.expected[item.id] = itemParts;
        batch.parts[item.id] = {};

        for (final part in itemParts) {
          final isMotion = part == _Part.motion;
          final checksum = isMotion ? motion!.checksum : item.checksum;
          if (present.contains(checksum) || _awaitingIndex.contains(checksum)) {
            batch.parts[item.id]![part] = Immich2DownloadStatus.saved;
            continue;
          }
          if (blocked.contains(_mismatchKey(checksum))) {
            batch.parts[item.id]![part] = Immich2DownloadStatus.savedMismatch;
            continue;
          }
          final taskId = _taskByChecksum[checksum] ?? _taskId(item.id, part);
          final waiting = _inFlight[taskId];
          // A task from an earlier process still belongs to the native downloader.
          // Its callback (or the next recovery) saves the file. Never enqueue it twice.
          if (waiting == null &&
              (active.contains(taskId) ||
                  activeChecksums.contains(checksum) ||
                  _deferred.containsKey(taskId) ||
                  _deferred.containsValue(checksum) ||
                  _saving.contains(taskId) ||
                  _publishing.containsKey(checksum))) {
            batch.parts[item.id]![part] = Immich2DownloadStatus.cancelled;
            continue;
          }
          final dependents = batch.pendingTasks.putIfAbsent(taskId, () => []);
          dependents.add((item.id, part));
          if (waiting != null) {
            if (dependents.length == 1) {
              waiting.add(batch);
            }
            continue;
          }
          _taskByChecksum[checksum] = taskId;
          _checksumByTask[taskId] = checksum;
          _inFlight[taskId] = [batch];
          final meta = _TaskMeta(
            account: account,
            itemId: item.id,
            part: part,
            checksum: checksum,
            relativePath: relativePath,
            takenAt: item.createdAt,
            isVideo: isMotion || item.type == AssetType.video,
            automatic: automatic,
          );
          final name = (isMotion ? motion!.name : item.name).replaceAll(RegExp(r'[/\\\x00]'), '_');
          final invalid = name.trim().isEmpty || name == '.' || name == '..';
          tasks.add(
            DownloadTask(
              taskId: taskId,
              // The original: its bytes are what the server's checksum was taken of (design §4).
              url: _originalUrl(isMotion ? item.livePhotoVideoId! : item.id),
              headers: headers,
              filename: invalid ? (meta.isVideo ? 'video.mp4' : 'photo.jpg') : name,
              // Its own folder per item: two items with the same name never share a temporary file.
              baseDirectory: BaseDirectory.temporary,
              directory: '$kImmich2DownloadGroup/${const Uuid().v4()}',
              group: kImmich2DownloadGroup,
              updates: Updates.statusAndProgress,
              retries: kImmich2DownloadRetries,
              requiresWiFi: meta.isVideo ? wifiVideos : wifiPhotos,
              metaData: meta.toJson(),
            ),
          );
        }
      }
    } catch (_) {
      // Registration is synchronous. Remove only this caller from any shared tasks.
      for (final id in batch.pendingTasks.keys) {
        final waiting = _inFlight[id];
        waiting?.remove(batch);
        if (waiting != null && waiting.isEmpty) {
          _inFlight.remove(id);
          _taskByChecksum.remove(_checksumByTask.remove(id));
        }
      }
      rethrow;
    }
    if (batch.pendingTasks.isEmpty) {
      await _finish(batch);
    }
    if (tasks.isNotEmpty) {
      final List<bool> accepted;
      try {
        accepted = await _transport.enqueueAll(tasks);
      } catch (error, stack) {
        _log.severe('Could not queue the downloads', error, stack);
        for (final task in tasks) {
          _end(task.taskId, Immich2DownloadStatus.failed);
        }
        return batch.completer.future;
      }
      for (var i = 0; i < tasks.length; i++) {
        if (i >= accepted.length || !accepted[i]) {
          _end(tasks[i].taskId, Immich2DownloadStatus.failed);
        }
      }
    }
    return batch.completer.future;
  }

  /// Saves and checks downloads that finished while the app was closed (no result: nobody is waiting for them).
  Future<void> recoverLeftovers() => _recovery ??= _recoverLeftovers().whenComplete(() => _recovery = null);

  Future<void> _recoverLeftovers() async {
    try {
      final leftovers = (await _transport.completedTasks()).where((task) => !_inFlight.containsKey(task.taskId));
      final completedIds = leftovers.map((task) => task.taskId).toSet();
      _deferred.removeWhere((id, _) => !completedIds.contains(id));
      final hashes = <String, String>{};
      for (final task in leftovers) {
        if (!_saving.add(task.taskId)) {
          continue;
        }
        try {
          _deferred.remove(task.taskId);
          final meta = _TaskMeta.fromJson(task.metaData);
          if (meta != null) {
            final (_, saved) = await _saveAndVerify(task, meta);
            if (_deferred.containsKey(task.taskId)) {
              continue;
            }
            if (saved?.hash != null) {
              hashes[saved!.localId] = saved.hash!;
            }
          }
          await _transport.deleteRecords([task.taskId]);
        } catch (error, stack) {
          // A failed native record cleanup must not prevent indexing this or earlier saves.
          _log.warning('Could not finish recovery of ${task.taskId}', error, stack);
        } finally {
          _saving.remove(task.taskId);
        }
      }
      if (hashes.isNotEmpty) {
        await _syncAndWriteHashes(hashes);
      }
    } catch (error, stack) {
      _log.warning('Could not save the downloads left from last time', error, stack);
    }
  }

  void _handleStatus(TaskStatusUpdate update) {
    // Native completion only means a temporary file exists. Activity waits for gallery verification.
    if (update.status != TaskStatus.complete) {
      _onStatus?.call(update);
    }
    if (!update.status.isFinalState) {
      return;
    }
    final taskId = update.task.taskId;
    final batches = _inFlight[taskId];
    switch (update.status) {
      case TaskStatus.complete:
        if (_deferred.containsKey(taskId) || !_saving.add(taskId)) {
          return;
        }
        final meta = _TaskMeta.fromJson(update.task.metaData);
        _completing++;
        final work = () async {
          var status = Immich2DownloadStatus.failed;
          try {
            if (meta != null) {
              final (result, saved) = await _saveAndVerify(update.task, meta);
              status = result;
              final hash = saved?.hash;
              if (saved != null && hash != null) {
                // A late local match also reports saved, but only a new verified copy counts once.
                if (status == Immich2DownloadStatus.saved && batches != null) {
                  batches.first.published.add(meta.itemId);
                }
                if (batches == null) {
                  // Queued before the app was last closed: nobody waits for it, but it still gets its fingerprint.
                  await _syncAndWriteHashes({saved.localId: hash});
                }
                for (final batch in batches ?? const <_Batch>[]) {
                  batch.hashes[saved.localId] = hash;
                }
              }
            }
            if (!_deferred.containsKey(taskId)) {
              await _transport.deleteRecords([taskId]);
            }
          } catch (error, stack) {
            _log.warning('After downloading $taskId', error, stack);
          } finally {
            _saving.remove(taskId);
            try {
              if (!_deferred.containsKey(taskId)) {
                _end(taskId, status);
                _onStatus?.call(
                  status == Immich2DownloadStatus.saved ? update : TaskStatusUpdate(update.task, TaskStatus.failed),
                );
              }
            } finally {
              if (--_completing == 0) {
                _quiet?.complete();
                _quiet = null;
              }
            }
          }
        }();
        for (final batch in batches ?? const <_Batch>[]) {
          batch.work.add(work);
        }
      case TaskStatus.notFound:
        _end(taskId, Immich2DownloadStatus.gone);
      case TaskStatus.canceled:
        _end(taskId, Immich2DownloadStatus.cancelled);
      default:
        _end(taskId, update.responseStatusCode == 404 ? Immich2DownloadStatus.gone : Immich2DownloadStatus.failed);
    }
  }

  /// Records how [taskId] ended in every batch waiting for it, and finishes the batches that have nothing left.
  void _end(String taskId, Immich2DownloadStatus status) {
    final batches = _inFlight.remove(taskId);
    if (batches == null) {
      return;
    }
    _taskByChecksum.remove(_checksumByTask.remove(taskId));
    for (final batch in batches) {
      for (final (itemId, part) in batch.pendingTasks.remove(taskId)!) {
        batch.parts[itemId]![part] = status;
      }
      if (batch.pendingTasks.isEmpty) {
        unawaited(_finish(batch));
      }
    }
  }

  Future<void> _finish(_Batch batch) async {
    try {
      await Future.wait(batch.work);
    } catch (_) {}
    try {
      if (batch.hashes.isNotEmpty) {
        await _syncAndWriteHashes(batch.hashes);
      }
    } catch (error, stack) {
      _log.warning('Local sync after the downloads failed', error, stack);
    }

    final statuses = <String, Immich2DownloadStatus>{};
    for (final entry in batch.parts.entries) {
      statuses[entry.key] = _itemStatus(entry.value, batch.expected[entry.key] ?? const {_Part.main});
    }
    final savedPaths = statuses.entries
        .where((entry) => entry.value == Immich2DownloadStatus.saved && batch.published.contains(entry.key))
        .map((entry) => batch.relativePaths[entry.key])
        .toSet();
    batch.completer.complete(
      Immich2DownloadResult(
        count: batch.published.where((id) => statuses[id] == Immich2DownloadStatus.saved).length,
        albums: savedPaths.length,
        statuses: statuses,
      ),
    );
  }

  /// A live photo is saved only when both its still and its video are; the still decides "gone".
  static Immich2DownloadStatus _itemStatus(Map<_Part, Immich2DownloadStatus> parts, Set<_Part> expected) {
    final main = parts[_Part.main] ?? Immich2DownloadStatus.failed;
    if (main != Immich2DownloadStatus.saved || !expected.contains(_Part.motion)) {
      return main;
    }
    final motion = parts[_Part.motion] ?? Immich2DownloadStatus.failed;
    return motion == Immich2DownloadStatus.gone ? Immich2DownloadStatus.failed : motion;
  }

  // Reconstruct from the downloader's trusted base, including during recovery. Never follow
  // a persisted path outside our group, even when discarding a previous account's download.
  static final _taskFolder = RegExp(
    r'^immich2_server_to_phone/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  Future<String?> _ownedFile(Task task) async {
    if (task is! DownloadTask ||
        task.group != kImmich2DownloadGroup ||
        task.baseDirectory != BaseDirectory.temporary ||
        !_taskFolder.hasMatch(task.directory) ||
        task.filename.trim().isEmpty ||
        task.filename == '.' ||
        task.filename == '..' ||
        RegExp(r'[/\\\x00]').hasMatch(task.filename)) {
      return null;
    }
    final root = await _transport.temporaryRoot();
    final directory = p.join(root, task.directory);
    final path = p.join(directory, task.filename);
    for (final component in [p.join(root, kImmich2DownloadGroup), directory, path]) {
      if (await FileSystemEntity.isLink(component)) {
        return null;
      }
    }
    return path;
  }

  /// Saves the downloaded file into MediaStore, deletes the temporary file, then fingerprints the saved copy and
  /// compares it with the server's checksum (design §5).
  Future<(Immich2DownloadStatus, _Saved?)> _saveAndVerify(Task task, _TaskMeta meta) async {
    final path = await _ownedFile(task);
    if (path == null) {
      return (Immich2DownloadStatus.failed, null);
    }
    // Legacy tasks lack an account. Their temporary bytes must never enter a signed-in gallery.
    if (meta.account == null || meta.account != _account()) {
      await _deleteQuietly(path);
      return (Immich2DownloadStatus.cancelled, null);
    }
    // Older queues can deliver two tasks for one checksum, even during recovery.
    final checksum = meta.checksum;
    if (checksum == null) {
      return _publish(task, meta);
    }
    final existing = _publishing[checksum];
    if (existing != null) {
      final (status, _) = await existing;
      await _deleteQuietly(path);
      // Only the publishing task indexes the newly saved copy.
      return (status, null);
    }
    final work = _publishing[checksum] = _publish(task, meta);
    try {
      return await work;
    } finally {
      unawaited(_publishing.remove(checksum));
    }
  }

  Future<(Immich2DownloadStatus, _Saved?)> _publish(Task task, _TaskMeta meta) async {
    final previous = _galleryTail;
    final done = Completer<void>();
    _galleryTail = done.future;
    try {
      await previous;
      return await _publishOne(task, meta);
    } finally {
      done.complete();
    }
  }

  // MediaStore and Drift can briefly disagree after a save, or backup can interrupt hashing.
  // Retry the full check on the temporary file. Never retry a gallery write.
  Future<bool> _galleryReady(_TaskMeta meta) async {
    for (final delay in [0, 150, 500, 1000]) {
      if (delay != 0) {
        await Future<void>.delayed(Duration(milliseconds: delay));
      }
      if (meta.account != _account()) {
        return false;
      }
      if (await _refreshGallery() &&
          (!meta.automatic || await Immich2MissingAssetsRepository(_db).countUnhashedLocal() == 0)) {
        return true;
      }
    }
    _log.warning('Gallery coverage or fingerprint check still incomplete after refresh retries');
    return false;
  }

  Future<(Immich2DownloadStatus, _Saved?)> _publishOne(Task task, _TaskMeta meta) async {
    String? filePath;
    String? localId;
    try {
      filePath = await _ownedFile(task);
      if (filePath == null) {
        return (Immich2DownloadStatus.failed, null);
      }
      if (!await File(filePath).exists()) {
        _log.warning('Downloaded file of ${task.taskId} is gone');
        return (Immich2DownloadStatus.failed, null);
      }
      final checksum = meta.checksum;
      if (checksum == null || base64Encode((await sha1.bind(File(filePath).openRead()).first).bytes) != checksum) {
        return (Immich2DownloadStatus.differs, null);
      }
      // Another app may have added this file while Android was transferring it.
      // Manual preview warns about unreadable files. Automatic sync must wait for full hashes.
      var covered = false;
      try {
        covered = await _galleryReady(meta);
      } catch (error, stack) {
        _log.warning('Could not verify gallery coverage', error, stack);
      }
      if (!covered) {
        // Live batches report the failure to their caller. After restart there is no
        // caller left to retry, so retain the verified file and its native record.
        if (!_inFlight.containsKey(task.taskId) && meta.account == _account()) {
          _deferred[task.taskId] = checksum;
          filePath = null;
          return (Immich2DownloadStatus.cancelled, null);
        }
        return (Immich2DownloadStatus.failed, null);
      }
      if ((await _onPhone([checksum])).isNotEmpty || _awaitingIndex.contains(checksum)) {
        return (Immich2DownloadStatus.saved, null);
      }
      if (meta.automatic && (await _blocked([checksum])).isNotEmpty) {
        return (Immich2DownloadStatus.savedMismatch, null);
      }
      // Hashing and gallery refresh may span logout or a server switch.
      if (meta.account != _account()) {
        return (Immich2DownloadStatus.cancelled, null);
      }
      localId = await _saver.save(
        filePath: filePath,
        title: task.filename,
        relativePath: meta.relativePath,
        takenAt: meta.takenAt,
        isVideo: meta.isVideo,
      );
    } catch (error, stack) {
      _log.severe('Could not save ${task.taskId}', error, stack);
    } finally {
      if (filePath != null) {
        await _deleteQuietly(filePath);
      }
    }
    if (localId == null) {
      return (Immich2DownloadStatus.failed, null);
    }

    // A restart while fingerprinting must not lead to another automatic copy.
    final table = _db.settingsEntity;
    final key = _mismatchKey(meta.checksum!);
    await _db
        .into(table)
        .insertOnConflictUpdate(
          SettingsEntityCompanion.insert(key: key, value: Value(localId), updatedAt: Value(DateTime.now())),
        );
    final hash = await _fingerprint(localId, task.taskId);
    final saved = _Saved(localId, hash);
    if (hash != meta.checksum) {
      _log.warning('Saved copy of ${task.taskId} differs from the server: $hash != ${meta.checksum}');
      return (Immich2DownloadStatus.savedMismatch, saved);
    }
    _awaitingIndex.add(hash!);
    await (_db.delete(table)..where((r) => r.key.equals(key))).go();
    return (Immich2DownloadStatus.saved, saved);
  }

  /// The phone's fingerprint of the saved copy [localId], or null when it can't be read. Upstream's native hashAssets
  /// cancels the call still running when a new one comes in (HASH_CANCELLED), so these go one at a time, and one
  /// cancelled by upstream's own hash job is asked for again.
  Future<String?> _fingerprint(String localId, String taskId) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final results = await _nativeSyncApi.hashAssets([localId], allowNetworkAccess: false);
        return results.isEmpty ? null : results.first.hash;
      } on PlatformException catch (error, stack) {
        if (error.code == 'HASH_CANCELLED' && attempt < kImmich2HashRetries) {
          continue;
        }
        _log.warning('Could not fingerprint the saved copy of $taskId', error, stack);
        return null;
      } catch (error, stack) {
        _log.warning('Could not fingerprint the saved copy of $taskId', error, stack);
        return null;
      }
    }
  }

  /// Runs upstream's local sync so the new files are in the local tables, then stores their fingerprints, so they
  /// show as merged (cloud + phone) and drop off the missing list.
  Future<void> _syncAndWriteHashes(Map<String, String> hashes) async {
    try {
      await _localSync();
      // A local sync already running when the files were saved may have missed them: run one more.
      if (await _countLocal(hashes.keys) < hashes.length) {
        await _localSync();
      }
      // A previous save may already have been edited while the rest of the batch downloaded.
      // Keep indexed fingerprints. Read the current bytes for files still missing one.
      final local = _db.localAssetEntity;
      for (final id in hashes.keys) {
        final query = _db.selectOnly(local)
          ..addColumns([local.updatedAt])
          ..where(local.id.equals(id) & local.checksum.isNull());
        final version = (await query.getSingleOrNull())?.read(local.updatedAt);
        if (version == null) {
          continue;
        }
        final hash = await _fingerprint(id, id);
        if (hash != null) {
          await writeCurrentHashes(_db, {id: version}, {id: hash});
        }
      }
    } finally {
      // A failed index write must not mask later edits. Publication checks the gallery again.
      _awaitingIndex.removeAll(hashes.values);
    }
  }

  Future<Set<String>> _onPhone(List<String> checksums) async {
    final local = _db.localAssetEntity;
    final found = <String>{};
    for (var start = 0; start < checksums.length; start += 500) {
      final query = _db.selectOnly(local)
        ..addColumns([local.checksum])
        ..where(local.checksum.isIn(checksums.skip(start).take(500)));
      for (final row in await query.get()) {
        found.add(row.read(local.checksum)!);
      }
    }
    return found;
  }

  Future<int> _countLocal(Iterable<String> ids) async {
    final lae = _db.localAssetEntity;
    final count = lae.id.count();
    final query = _db.selectOnly(lae)
      ..addColumns([count])
      ..where(lae.id.isIn(ids));
    return (await query.getSingle()).read(count) ?? 0;
  }

  /// Throws [Immich2NotEnoughSpaceException] when the phone lacks room for [items] (their sizes plus the largest
  /// one's temporary copy); queues nothing. [download] checks it too; the page calls it first so it knows whether to
  /// keep the selection (spec §3.7) before the downloads end.
  Future<void> checkSpace(List<MissingAsset> items) async {
    if (items.isEmpty) {
      return;
    }
    final motions = await _motionParts(items);
    final parts = {
      for (final item in items) item.checksum: item.fileSize ?? 0,
      for (final motion in motions.values) motion.checksum: motion.size ?? 0,
    };
    final present = await _onPhone(parts.keys.toList());
    parts.removeWhere((hash, _) => present.contains(hash) || _awaitingIndex.contains(hash));
    final sizes = parts.values;
    final total = sizes.fold<int>(0, (sum, size) => sum + size);
    if (total == 0) {
      return;
    }
    // Each file is downloaded to a temporary file first, then copied into the gallery.
    final needed = total + sizes.reduce((a, b) => a > b ? a : b);
    final free = await _freeBytes();
    if (free != null && free < needed) {
      throw Immich2NotEnoughSpaceException(neededBytes: needed, freeBytes: free);
    }
  }

  Future<List<Immich2AlbumRef>> _allAlbums() {
    final album = _db.remoteAlbumEntity;
    final query = _db.selectOnly(album)..addColumns([album.id, album.name, album.createdAt]);
    return query
        .map(
          (row) => Immich2AlbumRef(
            id: row.read(album.id)!,
            name: row.read(album.name)!,
            createdAt: row.read(album.createdAt)!,
          ),
        )
        .get();
  }

  /// The motion videos of the live photos among [items]: remote id → its name and checksum.
  Future<Map<String, ({String name, String checksum, int? size})>> _motionParts(List<MissingAsset> items) async {
    final ids = items.where(_hasSeparateMotion).map((item) => item.livePhotoVideoId!).toList();
    if (ids.isEmpty) {
      return const {};
    }
    final rae = _db.remoteAssetEntity;
    final exif = _db.remoteExifEntity;
    final owner = _ownerId();
    if (owner == null) {
      return const {};
    }
    final result = <String, ({String name, String checksum, int? size})>{};
    for (var start = 0; start < ids.length; start += 500) {
      final query = _db.selectOnly(rae)
        ..join([leftOuterJoin(exif, exif.assetId.equalsExp(rae.id))])
        ..addColumns([rae.id, rae.name, rae.checksum, exif.fileSize])
        ..where(
          rae.id.isIn(ids.skip(start).take(500)) &
              rae.ownerId.equals(owner) &
              rae.deletedAt.isNull() &
              rae.libraryId.isNull() &
              rae.visibility.equalsValue(AssetVisibility.hidden),
        );
      for (final row in await query.get()) {
        result[row.read(rae.id)!] = (
          name: row.read(rae.name)!,
          checksum: row.read(rae.checksum)!,
          size: row.read(exif.fileSize),
        );
      }
    }
    return result;
  }

  /// A live photo whose video is a separate file. An Android motion photo (".MP" in its name) carries the video
  /// inside the still, so only the still is downloaded, as upstream's download does.
  static bool _hasSeparateMotion(MissingAsset item) =>
      item.livePhotoVideoId != null && item.type == AssetType.image && !item.name.contains('.MP');

  static Future<void> _deleteQuietly(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
        await file.parent.delete(); // Non-recursive, only an empty per-task directory.
      }
    } catch (_) {}
  }
}
