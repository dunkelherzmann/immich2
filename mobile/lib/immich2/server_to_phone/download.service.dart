// Immich²: Server → phone. Downloads the chosen missing photos and videos into the phone's gallery
// (SPECIFICATION.md §3.5, docs/design/two-way-sync.md §4-5).
//
// Each item is fetched on upstream's transport (background_downloader, as upstream's own "Download"), in its own task
// group, with upstream's notification and upstream's download page showing the progress. The original file
// (edited=false) is saved through photo_manager into MediaStore under DCIM/Immich2/<first server album> (DCIM/Immich2
// itself for an item in no album) with its taken date, then fingerprinted with upstream's native hasher and checked
// against the server's checksum. Nothing here touches backup or upload: the copies match the server's checksums, so
// backup skips them (design §6).
// ignore_for_file: avoid_slow_async_io
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/server_to_phone/download_paths.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';
import 'package:immich_mobile/platform/native_sync_api.g.dart';
import 'package:immich_mobile/providers/background_sync.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/infrastructure/platform.provider.dart';
import 'package:immich_mobile/services/api.service.dart';
import 'package:immich_mobile/services/download.service.dart';
import 'package:immich_mobile/utils/image_url_builder.dart';
import 'package:logging/logging.dart';
import 'package:photo_manager/photo_manager.dart' hide AssetType;

/// background_downloader task group of Server → phone downloads.
const String kImmich2DownloadGroup = 'immich2_server_to_phone';

/// Network failures are retried this many times ("Waiting to retry") before "Download failed".
const int kImmich2DownloadRetries = 3;

/// A fingerprint cancelled by another caller of upstream's hasher is asked for again this many times.
const int kImmich2HashRetries = 5;

final immich2DownloadServiceProvider = Provider<Immich2DownloadService>((ref) {
  final service = Immich2DownloadService(
    db: ref.watch(driftProvider),
    nativeSyncApi: ref.watch(nativeSyncApiProvider),
    transport: Immich2BackgroundDownloaderTransport(),
    saver: const Immich2PhotoManagerSaver(),
    localSync: () => ref.read(backgroundSyncProvider).syncLocal(),
    freeBytes: immich2FreeBytes,
    // Upstream's download page (downloadStateProvider) listens to these on upstream's DownloadService.
    onStatus: (update) => ref.read(downloadServiceProvider).onImageDownloadStatus?.call(update),
    onProgress: (update) => ref.read(downloadServiceProvider).onTaskProgress?.call(update),
  );
  unawaited(service.recoverLeftovers());
  return service;
});

/// What happened to one item.
enum Immich2DownloadStatus {
  /// In DCIM/Immich2[/<album>] with its taken date, and its fingerprint matches the server's: it leaves the list.
  saved,

  /// Saved, but its fingerprint differs from the server's: the file is kept and the item stays listed.
  differs,

  /// Network or server error after the retries, or the phone refused the file: it stays listed (Download again retries).
  failed,

  /// The server no longer has it (404): it leaves the list.
  gone,

  /// Stopped with ✕ on upstream's task tile: it stays listed; what was already saved stays.
  cancelled,
}

class Immich2DownloadResult {
  /// Items saved and checked: "{count} downloaded to DCIM/Immich2, in {albums} albums".
  final int count;

  /// Distinct phone albums the saved items went to; DCIM/Immich2 itself counts as one (the gallery shows "Immich2").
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

  Future<void> deleteRecords(List<String> taskIds);

  /// Where the downloaded file of [task] is.
  Future<String> filePath(Task task);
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
  Future<List<Task>> completedTasks() async {
    final records = await _downloader.database.allRecordsWithStatus(TaskStatus.complete, group: kImmich2DownloadGroup);
    return records.map((record) => record.task).toList();
  }

  @override
  Future<void> deleteRecords(List<String> taskIds) => _downloader.database.deleteRecordsWithIds(taskIds);

  @override
  Future<String> filePath(Task task) => task.filePath();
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
  final String itemId;
  final _Part part;
  final String? checksum;
  final String relativePath;
  final DateTime takenAt;
  final bool isVideo;

  const _TaskMeta({
    required this.itemId,
    required this.part,
    required this.checksum,
    required this.relativePath,
    required this.takenAt,
    required this.isVideo,
  });

  String toJson() => json.encode({
    'immich2': 1,
    'item': itemId,
    'part': part.name,
    'checksum': checksum,
    'path': relativePath,
    'taken': takenAt.toUtc().millisecondsSinceEpoch,
    'video': isVideo,
  });

  static _TaskMeta? fromJson(String raw) {
    try {
      final map = json.decode(raw) as Map<String, dynamic>;
      if (map['immich2'] != 1) {
        return null;
      }
      return _TaskMeta(
        itemId: map['item'] as String,
        part: _Part.values.byName(map['part'] as String),
        checksum: map['checksum'] as String?,
        relativePath: map['path'] as String,
        takenAt: DateTime.fromMillisecondsSinceEpoch(map['taken'] as int, isUtc: true),
        isVideo: map['video'] as bool,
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
  final Set<String> pendingTasks = {};
  final List<Future<void>> work = [];
  final Map<String, String> hashes = {}; // MediaStore id → fingerprint, written after local sync
  final completer = Completer<Immich2DownloadResult>();

  _Batch(this.relativePaths);
}

class Immich2DownloadService {
  final Drift _db;
  final NativeSyncApi _nativeSyncApi;
  final Immich2DownloadTransport _transport;
  final Immich2MediaSaver _saver;
  final Future<void> Function() _localSync;
  final Future<int?> Function() _freeBytes;
  final void Function(TaskStatusUpdate)? _onStatus;
  final void Function(TaskProgressUpdate)? _onProgress;
  final String Function(String remoteId) _originalUrl;
  final Map<String, String> Function() _headers;
  final _log = Logger('Immich2DownloadService');

  /// Task id → the batches waiting for it (a second Download of an item still in flight waits for the same task).
  final Map<String, List<_Batch>> _inFlight = {};

  /// Task ids whose file is being saved now, so a status update and [recoverLeftovers] never save one twice.
  final Set<String> _saving = {};

  /// The last fingerprint asked for: the next waits for it (upstream's hasher cancels a call still running).
  Future<void> _hashing = Future.value();

  Immich2DownloadService({
    required this._db,
    required this._nativeSyncApi,
    required this._transport,
    required this._saver,
    required this._localSync,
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

  /// Checks free space first ([Immich2NotEnoughSpaceException], nothing queued), then queues every item and completes
  /// when each has ended. By then upstream's local sync has run and the new files carry their fingerprints, so a fresh
  /// `getMissing()` no longer lists the saved ones.
  Future<Immich2DownloadResult> download(List<MissingAsset> assets) async {
    final items = {for (final asset in assets) asset.id: asset}.values.toList();
    if (items.isEmpty) {
      return const Immich2DownloadResult(count: 0, albums: 0, statuses: {});
    }

    await checkSpace(items);

    final folders = immich2AlbumFolders(await _allAlbums());
    final motions = await _motionParts(items);
    final batch = _Batch({for (final item in items) item.id: immich2RelativePath(item.firstAlbum?.id, folders)});
    final headers = _headers();
    final tasks = <DownloadTask>[];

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
        final taskId = _taskId(item.id, part);
        final waiting = _inFlight[taskId];
        batch.pendingTasks.add(taskId);
        if (waiting != null) {
          waiting.add(batch);
          continue;
        }
        _inFlight[taskId] = [batch];
        final isMotion = part == _Part.motion;
        final meta = _TaskMeta(
          itemId: item.id,
          part: part,
          checksum: isMotion ? motion!.checksum : item.checksum,
          relativePath: relativePath,
          takenAt: item.createdAt,
          isVideo: isMotion || item.type == AssetType.video,
        );
        tasks.add(
          DownloadTask(
            taskId: taskId,
            // The original: its bytes are what the server's checksum was taken of (design §4).
            url: _originalUrl(isMotion ? item.livePhotoVideoId! : item.id),
            headers: headers,
            filename: isMotion ? motion!.name : item.name,
            // Its own folder per item: two items with the same name never share a temporary file.
            baseDirectory: BaseDirectory.temporary,
            directory: '$kImmich2DownloadGroup/${item.id}',
            group: kImmich2DownloadGroup,
            updates: Updates.statusAndProgress,
            retries: kImmich2DownloadRetries,
            metaData: meta.toJson(),
          ),
        );
      }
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
  Future<void> recoverLeftovers() async {
    try {
      final leftovers = (await _transport.completedTasks()).where((task) => !_inFlight.containsKey(task.taskId));
      final hashes = <String, String>{};
      for (final task in leftovers) {
        if (!_saving.add(task.taskId)) {
          continue;
        }
        try {
          final meta = _TaskMeta.fromJson(task.metaData);
          if (meta != null) {
            final (_, saved) = await _saveAndVerify(task, meta);
            if (saved?.hash != null) {
              hashes[saved!.localId] = saved.hash!;
            }
          }
          await _transport.deleteRecords([task.taskId]);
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
    _onStatus?.call(update);
    if (!update.status.isFinalState) {
      return;
    }
    final taskId = update.task.taskId;
    final batches = _inFlight[taskId];
    switch (update.status) {
      case TaskStatus.complete:
        if (!_saving.add(taskId)) {
          return;
        }
        final meta = _TaskMeta.fromJson(update.task.metaData);
        final work = () async {
          var status = Immich2DownloadStatus.failed;
          try {
            if (meta != null) {
              final (result, saved) = await _saveAndVerify(update.task, meta);
              status = result;
              final hash = saved?.hash;
              if (saved != null && hash != null) {
                if (batches == null) {
                  // Queued before the app was last closed: nobody waits for it, but it still gets its fingerprint.
                  await _syncAndWriteHashes({saved.localId: hash});
                }
                for (final batch in batches ?? const <_Batch>[]) {
                  batch.hashes[saved.localId] = hash;
                }
              }
            }
            await _transport.deleteRecords([taskId]);
          } catch (error, stack) {
            _log.warning('After downloading $taskId', error, stack);
          } finally {
            _saving.remove(taskId);
            _end(taskId, status);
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
    final isMotion = taskId.endsWith('_motion');
    final itemId = taskId.substring('immich2_'.length, isMotion ? taskId.length - '_motion'.length : taskId.length);
    for (final batch in batches) {
      batch.parts[itemId]?[isMotion ? _Part.motion : _Part.main] = status;
      batch.pendingTasks.remove(taskId);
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
        .where((entry) => entry.value == Immich2DownloadStatus.saved)
        .map((entry) => batch.relativePaths[entry.key])
        .toSet();
    batch.completer.complete(
      Immich2DownloadResult(
        count: statuses.values.where((status) => status == Immich2DownloadStatus.saved).length,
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

  /// Saves the downloaded file into MediaStore, deletes the temporary file, then fingerprints the saved copy and
  /// compares it with the server's checksum (design §5).
  Future<(Immich2DownloadStatus, _Saved?)> _saveAndVerify(Task task, _TaskMeta meta) async {
    String? filePath;
    String? localId;
    try {
      filePath = await _transport.filePath(task);
      if (!await File(filePath).exists()) {
        _log.warning('Downloaded file of ${task.taskId} is gone');
        return (Immich2DownloadStatus.failed, null);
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

    final hash = await _fingerprint(localId, task.taskId);
    final saved = _Saved(localId, hash);
    if (meta.checksum == null) {
      return (Immich2DownloadStatus.saved, saved);
    }
    if (hash != meta.checksum) {
      _log.warning('Saved copy of ${task.taskId} differs from the server: $hash != ${meta.checksum}');
      return (Immich2DownloadStatus.differs, saved);
    }
    return (Immich2DownloadStatus.saved, saved);
  }

  /// The phone's fingerprint of the saved copy [localId], or null when it can't be read. Upstream's native hashAssets
  /// cancels the call still running when a new one comes in (HASH_CANCELLED), so these go one at a time, and one
  /// cancelled by upstream's own hash job is asked for again.
  Future<String?> _fingerprint(String localId, String taskId) {
    final previous = _hashing;
    final done = Completer<void>();
    _hashing = done.future;
    return () async {
      try {
        await previous;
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
      } finally {
        done.complete();
      }
    }();
  }

  /// Runs upstream's local sync so the new files are in the local tables, then stores their fingerprints, so they
  /// show as merged (cloud + phone) and drop off the missing list.
  Future<void> _syncAndWriteHashes(Map<String, String> hashes) async {
    await _localSync();
    // A local sync already running when the files were saved may have missed them: run one more.
    if (await _countLocal(hashes.keys) < hashes.length) {
      await _localSync();
    }
    await _db.localAssetRepository.updateHashes(hashes);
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
    final sizes = items.map((item) => item.fileSize ?? 0);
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
  Future<Map<String, ({String name, String checksum})>> _motionParts(List<MissingAsset> items) async {
    final ids = items.where(_hasSeparateMotion).map((item) => item.livePhotoVideoId!).toList();
    if (ids.isEmpty) {
      return const {};
    }
    final rae = _db.remoteAssetEntity;
    final query = _db.selectOnly(rae)
      ..addColumns([rae.id, rae.name, rae.checksum])
      ..where(rae.id.isIn(ids));
    final rows = await query.get();
    return {for (final row in rows) row.read(rae.id)!: (name: row.read(rae.name)!, checksum: row.read(rae.checksum)!)};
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
      }
    } catch (_) {}
  }
}
