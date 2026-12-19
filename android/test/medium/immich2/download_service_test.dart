// Immich²: Server → phone downloads: where each file lands, its taken date, the fingerprint check, and how each item
// ends (docs/design/two-way-sync.md §4-5, SPECIFICATION.md §3.5, §3.7).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/enums.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.drift.dart';
import 'package:immich_mobile/data/db/main/table/remote/exif.drift.dart';
import 'package:immich_mobile/domain/models/album/local_album.model.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/services/device_permission.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_sync.provider.dart';
import 'package:immich_mobile/immich2/server_to_phone/download.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/download_paths.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_assets.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/backup.repository.dart';
import 'package:immich_mobile/platform/native_sync_api.g.dart';
import 'package:immich_mobile/providers/asset_viewer/download.provider.dart';
import 'package:immich_mobile/providers/gallery_permission.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/services/download.service.dart';
import 'package:immich_mobile/utils/option.dart';
import 'package:mocktail/mocktail.dart';

import '../../service.mocks.dart';
import '../repository_context.dart';

String fingerprint(String id) => base64Encode(sha1.convert(utf8.encode('bytes of $id')).bytes);

class _GalleryAccess extends Mock implements DevicePermissionService {}

class _ActivityCallbacks extends Mock implements DownloadService {
  @override
  void Function(TaskStatusUpdate)? onImageDownloadStatus;
  @override
  void Function(TaskProgressUpdate)? onTaskProgress;
}

/// background_downloader stand-in: keeps what was queued; the test ends each task by hand.
/// Holds one task's record cleanup until the test releases it.
class _Hold {
  final reached = Completer<void>();
  final release = Completer<void>();
}

class _FakeTransport implements Immich2DownloadTransport {
  late void Function(TaskStatusUpdate) onStatus;
  final queued = <DownloadTask>[];
  final deleted = <String>[];
  final leftovers = <Task>[];
  final active = <String>{};
  final holds = <String, _Hold>{};

  Future<Set<String>> Function()? readActive;

  final nativeTasks = <Task>[];

  @override
  Future<List<Task>> activeTasks() async {
    final ids = await (readActive?.call() ?? Future.value(active));
    return [...nativeTasks, for (final id in ids) DownloadTask(taskId: id, url: 'https://server/$id')];
  }

  final Directory dir;
  bool refuse = false;
  bool failCleanup = false;

  _FakeTransport(this.dir);

  @override
  void listen({
    required void Function(TaskStatusUpdate) onStatus,
    required void Function(TaskProgressUpdate) onProgress,
  }) => this.onStatus = onStatus;

  @override
  Future<List<bool>> enqueueAll(List<DownloadTask> tasks) async {
    queued.addAll(tasks);
    return [for (final _ in tasks) !refuse];
  }

  @override
  Future<List<Task>> completedTasks() async => List.of(leftovers);

  @override
  Future<void> deleteRecords(List<String> taskIds) async {
    if (failCleanup) {
      throw StateError('test cleanup failure');
    }
    for (final id in taskIds) {
      final hold = holds[id];
      if (hold != null) {
        hold.reached.complete();
        await hold.release.future;
        // One event-loop turn after the release, as real I/O takes: teardown's microtasks alone would finish the work first.
        await Future<void>.delayed(Duration.zero);
      }
    }
    deleted.addAll(taskIds);
    leftovers.removeWhere((task) => taskIds.contains(task.taskId));
  }

  @override
  Future<String> temporaryRoot() async => dir.path;

  Future<String> filePath(Task task) async {
    final folder = await Directory('${dir.path}/${task.directory}').create(recursive: true);
    return '${folder.path}/${task.filename}';
  }

  DownloadTask task(String taskId) => queued.lastWhere((task) => task.taskId == taskId);

  /// The download of [taskId] finished: its temporary file exists, then the status arrives.
  Future<void> complete(String taskId) async {
    final task = this.task(taskId);
    await File(await filePath(task)).writeAsString('bytes of ${taskId.substring('immich2_'.length).split('_').last}');
    onStatus(TaskStatusUpdate(task, TaskStatus.complete));
  }

  void end(String taskId, TaskStatus status, {int? code}) =>
      onStatus(TaskStatusUpdate(task(taskId), status, null, null, null, code));
}

class _Save {
  final String filePath;
  final String title;
  final String relativePath;
  final DateTime takenAt;
  final bool isVideo;
  final bool fileExisted;

  _Save(this.filePath, this.title, this.relativePath, this.takenAt, this.isVideo, this.fileExisted);
}

/// MediaStore stand-in: each save gets the id `local-<n>`.
class _FakeSaver implements Immich2MediaSaver {
  final saves = <_Save>[];
  bool refuse = false;

  @override
  Future<String?> save({
    required String filePath,
    required String title,
    required String relativePath,
    required DateTime takenAt,
    required bool isVideo,
  }) async {
    saves.add(_Save(filePath, title, relativePath, takenAt, isVideo, File(filePath).existsSync()));
    return refuse ? null : 'local-${saves.length}';
  }
}

void main() {
  late MediumRepositoryContext ctx;
  late MockNativeSyncApi native;
  late Directory dir;
  late _FakeTransport transport;
  late _FakeSaver saver;
  late Immich2DownloadService sut;
  late int localSyncs;
  bool failIndex = false;
  late _ActivityCallbacks activity;
  late ProviderContainer container;
  late List<TaskStatus> emitted;
  TaskStatus activityStatus() => container.read(downloadStateProvider).taskProgress['immich2_a']!.status;
  int? freeBytes;
  late String owner;
  late String server;
  late String endpoint;
  late bool signedIn;
  late Future<bool> Function() refresh;
  bool rejectUrl = false;

  /// Fingerprint the phone computes for each saved copy, by MediaStore id.
  late Map<String, String> phoneHashes;

  setUpAll(() {
    registerFallbackValue(<String>[]);
  });

  setUp(() async {
    ctx = MediumRepositoryContext();
    owner = (await ctx.newUser()).id;
    server = 'https://server';
    endpoint = server;
    signedIn = true;
    native = MockNativeSyncApi();
    dir = await Directory.systemTemp.createTemp('immich2_download_test');
    transport = _FakeTransport(dir);
    saver = _FakeSaver();
    phoneHashes = {};
    localSyncs = 0;
    failIndex = false;
    freeBytes = null;
    when(() => native.hashAssets(any(), allowNetworkAccess: any(named: 'allowNetworkAccess'))).thenAnswer((inv) async {
      final ids = inv.positionalArguments.first as List<String>;
      return [for (final id in ids) HashResult(assetId: id, hash: phoneHashes[id])];
    });
    rejectUrl = false;
    refresh = () async => true;
    activity = _ActivityCallbacks();
    emitted = [];
    container = ProviderContainer(overrides: [downloadServiceProvider.overrideWithValue(activity)]);
    addTearDown(container.dispose);
    container.read(downloadStateProvider);
    sut = Immich2DownloadService(
      onStatus: (update) {
        emitted.add(update.status);
        activity.onImageDownloadStatus!(update);
      },
      ownerId: () => signedIn ? owner : null,
      serverEndpoint: () => server,
      refreshGallery: () => refresh(),
      db: ctx.db,
      nativeSyncApi: native,
      transport: transport,
      saver: saver,
      // Upstream's local sync: every saved copy becomes a local asset, without a checksum yet.
      localSync: () async {
        localSyncs++;
        if (failIndex) {
          throw StateError('test index failure');
        }
        for (var i = 1; i <= saver.saves.length; i++) {
          final id = 'local-$i';
          final exists = await (ctx.db.select(ctx.db.localAssetEntity)..where((t) => t.id.equals(id))).get();
          if (exists.isEmpty) {
            await ctx.newLocalAsset(id: id, checksumOption: const Option.none());
          }
        }
      },
      freeBytes: () async => freeBytes,
      originalUrl: (id) =>
          rejectUrl && id == 'b' ? throw StateError('test construction') : '$endpoint/assets/$id/original?edited=false',
      headers: () => const {'x-test': '1'},
    );
    // Runs before container.dispose: a completion no download waits for still reports to the activity.
    addTearDown(() => sut.idle);
  });

  tearDown(() async {
    await ctx.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> motionAsset(String id, String user, AssetVisibility visibility) async {
    await ctx.newRemoteAsset(ownerId: user, id: id, checksum: fingerprint(id), type: .video, visibility: visibility);
    // The test context assigns an external library by default.
    await (ctx.db.update(
      ctx.db.remoteAssetEntity,
    )..where((t) => t.id.equals(id))).write(const RemoteAssetEntityCompanion(libraryId: Value(null)));
  }

  MissingAsset item(
    String id, {
    List<MissingAssetAlbum> albums = const [],
    AssetType type = AssetType.image,
    String? name,
    String? livePhotoVideoId,
    int? fileSize,
    DateTime? createdAt,
  }) => MissingAsset(
    id: id,
    checksum: fingerprint(id),
    name: name ?? '$id.jpg',
    type: type,
    createdAt: createdAt ?? DateTime.utc(2024, 7, 14, 9, 30),
    albums: albums,
    livePhotoVideoId: livePhotoVideoId,
    fileSize: fileSize,
  );

  Future<String?> localChecksum(String id) async =>
      (await (ctx.db.select(ctx.db.localAssetEntity)..where((t) => t.id.equals(id))).getSingleOrNull())?.checksum;

  group('folder names', () {
    test('characters Android refuses become _, leading dots and trailing spaces and dots go', () {
      expect(immich2FolderName('Trip: Rome/Naples'), 'Trip_ Rome_Naples');
      expect(immich2FolderName(r'a\b*c?d"e<f>g|h'), 'a_b_c_d_e_f_g_h');
      expect(immich2FolderName('..hidden'), 'hidden');
      expect(immich2FolderName('. .hidden'), 'hidden');
      expect(immich2FolderName('Summer. . '), 'Summer');
      expect(immich2FolderName('tab\there'), 'tab_here');
      expect(immich2FolderName('Ünïcödé 🌍'), 'Ünïcödé 🌍');
    });

    test('an empty result becomes "Album"', () {
      expect(immich2FolderName(''), 'Album');
      expect(immich2FolderName(' ... '), 'Album');
    });

    test('same cleaned names, case-insensitively, get (2), (3) in the order the albums were made', () {
      final folders = immich2AlbumFolders([
        Immich2AlbumRef(id: 'c', name: 'TRIP', createdAt: DateTime.utc(2023)),
        Immich2AlbumRef(id: 'a', name: 'Trip', createdAt: DateTime.utc(2021)),
        Immich2AlbumRef(id: 'b', name: 'Trip?', createdAt: DateTime.utc(2022)),
        Immich2AlbumRef(id: 'd', name: 'Trip (2)', createdAt: DateTime.utc(2020)),
        Immich2AlbumRef(id: 'e', name: 'Home', createdAt: DateTime.utc(2024)),
      ]);
      expect(folders, {'d': 'Trip (2)', 'a': 'Trip', 'b': 'Trip_', 'c': 'TRIP (3)', 'e': 'Home'});
    });

    test('ties on the creation date are ordered by id, so every check numbers them the same', () {
      final when = DateTime.utc(2022);
      final one = immich2AlbumFolders([
        Immich2AlbumRef(id: 'y', name: 'Trip', createdAt: when),
        Immich2AlbumRef(id: 'x', name: 'Trip', createdAt: when),
      ]);
      expect(one, {'x': 'Trip', 'y': 'Trip (2)'});
    });

    test('an item in an album goes to DCIM/<folder>, one in no album to DCIM', () {
      expect(immich2RelativePath('a', {'a': 'Trip'}), 'DCIM/Trip');
      expect(immich2RelativePath(null, {'a': 'Trip'}), 'DCIM');
    });
  });

  test(
    'saves each original in its first album folder with its taken date, verified, and reports {count, albums}',
    () async {
      final older = await ctx.newRemoteAlbum(
        ownerId: owner,
        id: 'album-old',
        name: 'Trip',
        createdAt: DateTime.utc(2020),
      );
      await ctx.newRemoteAlbum(ownerId: owner, id: 'album-new', name: 'trip', createdAt: DateTime.utc(2021));
      await ctx.newRemoteAlbum(ownerId: owner, id: 'album-home', name: 'Home/Garden', createdAt: DateTime.utc(2022));
      final trip = MissingAssetAlbum(id: older.id, name: 'Trip');
      const tripToo = MissingAssetAlbum(id: 'album-new', name: 'trip');
      const home = MissingAssetAlbum(id: 'album-home', name: 'Home/Garden');
      final taken = DateTime.utc(2019, 5, 1, 12);

      final result = sut.download([
        item('a', albums: [trip, tripToo], createdAt: taken),
        item('b', albums: [tripToo]),
        item('c', albums: [home], type: AssetType.video, name: 'c.mp4'),
        item('d'),
      ]);
      await pumpEventQueue();

      expect(transport.queued.map((task) => task.taskId), ['immich2_a', 'immich2_b', 'immich2_c', 'immich2_d']);
      final taskA = transport.task('immich2_a');
      expect(taskA.url, 'https://server/assets/a/original?edited=false', reason: 'the original, not the edited file');
      expect(taskA.headers, {'x-test': '1'});
      expect(taskA.group, kImmich2DownloadGroup);
      expect(taskA.filename, 'a.jpg');
      expect(taskA.retries, kImmich2DownloadRetries);
      expect(taskA.directory, startsWith('$kImmich2DownloadGroup/'));
      expect(transport.queued.map((task) => task.directory).toSet(), hasLength(4));

      for (final id in ['a', 'b', 'c', 'd']) {
        phoneHashes['local-${saver.saves.length + 1}'] = fingerprint(id);
        await transport.complete('immich2_$id');
        await pumpEventQueue();
      }
      final done = await result;

      expect(saver.saves.map((save) => save.relativePath), ['DCIM/Trip', 'DCIM/trip (2)', 'DCIM/Home_Garden', 'DCIM']);
      expect(saver.saves.first.takenAt, taken);
      expect(saver.saves.map((save) => save.isVideo), [false, false, true, false]);
      expect(saver.saves.every((save) => save.fileExisted), isTrue);
      expect(dir.listSync(recursive: true).whereType<File>(), isEmpty, reason: 'temporary files are deleted');
      expect(done.count, 4);
      expect(done.albums, 4);
      expect(done.statuses.values.toSet(), {Immich2DownloadStatus.saved});
      expect(transport.deleted, containsAll(['immich2_a', 'immich2_b', 'immich2_c', 'immich2_d']));
      // After the batch: upstream's local sync ran once, and the new local assets carry the server's checksums.
      expect(localSyncs, 1);
      expect(await localChecksum('local-1'), fingerprint('a'));
      expect(await localChecksum('local-4'), fingerprint('d'));
    },
  );

  for (final indexed in [true, false]) {
    test('a photo edited while a video downloads keeps its new fingerprint (indexed: $indexed)', () async {
      final result = sut.download([item('a'), item('b', type: AssetType.video)]);
      await pumpEventQueue();
      phoneHashes.addAll({'local-1': fingerprint('a'), 'local-2': fingerprint('b')});
      await transport.complete('immich2_a');
      while (!transport.deleted.contains('immich2_a')) {
        await pumpEventQueue();
      }
      phoneHashes['local-1'] = fingerprint('edited');
      if (indexed) {
        await ctx.newLocalAsset(id: 'local-1', checksumOption: Option.some(fingerprint('edited')));
      }
      await transport.complete('immich2_b');
      await result;
      expect(await localChecksum('local-1'), fingerprint('edited'));
      expect(await localChecksum('local-2'), fingerprint('b'));
    });
  }

  test('recovery cleanup failure still indexes the saved file and allows restore after an edit', () async {
    final items = [item('a')];
    final first = sut.download(items);
    await pumpEventQueue();
    final task = transport.queued.single;
    await File(await transport.filePath(task)).writeAsString('bytes of a');
    sut.markInterrupted(items);
    await first;
    transport.leftovers.add(task);
    transport.failCleanup = true;
    phoneHashes['local-1'] = fingerprint('a');
    await sut.recoverLeftovers();
    expect(await localChecksum('local-1'), fingerprint('a'));
    transport.failCleanup = false;
    phoneHashes['local-1'] = fingerprint('edited');
    await ctx.db.localAssetRepository.updateHashes({'local-1': fingerprint('edited')});
    phoneHashes['local-2'] = fingerprint('a');
    final retry = sut.download(items);
    await pumpEventQueue();
    expect(transport.queued, hasLength(2));
    await transport.complete('immich2_a');
    expect((await retry).count, 1);
    expect(await localChecksum('local-1'), fingerprint('edited'));
  });

  test('an index failure does not hide a later edit on retry', () async {
    failIndex = true;
    phoneHashes['local-1'] = fingerprint('a');
    final first = sut.download([item('a')]);
    await pumpEventQueue();
    await transport.complete('immich2_a');
    await first;
    failIndex = false;
    phoneHashes['local-1'] = fingerprint('edited');
    await ctx.newLocalAsset(id: 'local-1', checksumOption: Option.some(fingerprint('edited')));
    phoneHashes['local-2'] = fingerprint('a');
    final retry = sut.download([item('a')]);
    await pumpEventQueue();
    expect(transport.queued, hasLength(2));
    await transport.complete('immich2_a');
    expect((await retry).count, 1);
    expect(await localChecksum('local-1'), fingerprint('edited'));
  });

  test('items in the same folder count as one album', () async {
    final result = sut.download([item('a'), item('b')]);
    await pumpEventQueue();
    phoneHashes.addAll({'local-1': fingerprint('a'), 'local-2': fingerprint('b')});
    await transport.complete('immich2_a');
    await transport.complete('immich2_b');
    final done = await result;
    expect((done.count, done.albums), (2, 1));
  });

  test('a saved copy whose fingerprint differs is kept and marked savedMismatch', () async {
    final result = sut.download([item('a'), item('b')]);
    await pumpEventQueue();
    phoneHashes.addAll({'local-1': 'something else', 'local-2': fingerprint('b')});
    await transport.complete('immich2_a');
    await transport.complete('immich2_b');
    final done = await result;

    expect(done.statuses, {'a': Immich2DownloadStatus.savedMismatch, 'b': Immich2DownloadStatus.saved});
    expect((done.count, done.albums), (1, 1));
    expect(await localChecksum('local-1'), 'something else', reason: 'the file is kept, with its own fingerprint');
  });

  test('a second completion waits for the previous gallery fingerprint and retries an incomplete scan', () async {
    final hashing = Completer<void>();
    final release = Completer<void>();
    when(() => native.hashAssets(any(), allowNetworkAccess: any(named: 'allowNetworkAccess'))).thenAnswer((inv) async {
      final id = (inv.positionalArguments.first as List<String>).single;
      if (id == 'local-1') {
        hashing.complete();
        await release.future;
      }
      return [HashResult(assetId: id, hash: fingerprint(id == 'local-1' ? 'a' : 'b'))];
    });
    var scans = 0;
    refresh = () async {
      scans++;
      if (scans == 2) {
        return false; // MediaStore contains a but the local index is stale.
      }
      if (scans == 3) {
        await ctx.newLocalAsset(id: 'local-1', checksumOption: const Option.none());
      }
      if (scans == 4) {
        await ctx.db.localAssetRepository.updateHashes({'local-1': fingerprint('a')});
      }
      return true;
    };
    final result = sut.download([item('a'), item('b')], automatic: true);
    await pumpEventQueue();
    await transport.complete('immich2_a');
    await hashing.future;
    await transport.complete('immich2_b');
    await pumpEventQueue();
    expect(scans, 1);
    release.complete();
    final done = await result;
    expect(scans, 4);
    expect(done.count, 2);
    expect(saver.saves, hasLength(2));
    expect(transport.queued, hasLength(2));
  });

  test('copies saved at the same moment are all fingerprinted, though the hasher cancels a running call', () async {
    // Upstream's native hashAssets cancels the call still running when a new one comes in (HASH_CANCELLED), and its
    // own hash job may start one at any time. The emulator showed it: two of seven copies came back "differs".
    Completer<List<HashResult>>? running;
    var cancelledByOthers = 1;
    when(() => native.hashAssets(any(), allowNetworkAccess: any(named: 'allowNetworkAccess'))).thenAnswer((inv) {
      final previous = running;
      if (previous != null && !previous.isCompleted) {
        previous.completeError(PlatformException(code: 'HASH_CANCELLED', message: 'Hashing operation was cancelled'));
      }
      final ids = inv.positionalArguments.first as List<String>;
      final call = running = Completer<List<HashResult>>();
      Timer(const Duration(milliseconds: 5), () {
        if (call.isCompleted) {
          return;
        }
        if (cancelledByOthers-- > 0) {
          // Upstream's hash job started meanwhile.
          call.completeError(PlatformException(code: 'HASH_CANCELLED', message: 'Hashing operation was cancelled'));
          return;
        }
        call.complete([for (final id in ids) HashResult(assetId: id, hash: phoneHashes[id])]);
      });
      return call.future;
    });

    final result = sut.download([item('a'), item('b'), item('c')]);
    await pumpEventQueue();
    phoneHashes.addAll({'local-1': fingerprint('a'), 'local-2': fingerprint('b'), 'local-3': fingerprint('c')});
    await transport.complete('immich2_a');
    await transport.complete('immich2_b');
    await transport.complete('immich2_c');
    final done = await result;

    expect(done.statuses.values.toSet(), {Immich2DownloadStatus.saved});
    expect(await localChecksum('local-2'), fingerprint('b'));
  });

  test('failed, 404, cancelled and refused items end as failed, gone, cancelled', () async {
    final result = sut.download([item('net'), item('gone'), item('gone404'), item('stop'), item('ok')]);
    await pumpEventQueue();
    transport.end('immich2_net', TaskStatus.failed, code: 503);
    transport.end('immich2_gone', TaskStatus.notFound);
    transport.end('immich2_gone404', TaskStatus.failed, code: 404);
    transport.end('immich2_stop', TaskStatus.canceled);
    // Waiting to retry is not an end.
    transport.end('immich2_ok', TaskStatus.waitingToRetry);
    phoneHashes['local-1'] = fingerprint('ok');
    await transport.complete('immich2_ok');
    final done = await result;

    expect(done.statuses, {
      'net': Immich2DownloadStatus.failed,
      'gone': Immich2DownloadStatus.gone,
      'gone404': Immich2DownloadStatus.gone,
      'stop': Immich2DownloadStatus.cancelled,
      'ok': Immich2DownloadStatus.saved,
    });
    expect(done.count, 1);
  });

  test('when the phone refuses to save the file, the item failed and nothing is synced', () async {
    saver.refuse = true;
    final result = sut.download([item('a')]);
    await pumpEventQueue();
    activity.onTaskProgress!(TaskProgressUpdate(transport.task('immich2_a'), 0.5));
    await transport.complete('immich2_a');
    final done = await result;
    expect(emitted, [TaskStatus.failed]);
    expect(activityStatus(), TaskStatus.failed);
    expect(done.statuses['a'], Immich2DownloadStatus.failed);
    expect(localSyncs, 0);
    expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('when the transport refuses a task, that item failed at once', () async {
    transport.refuse = true;
    final done = await sut.download([item('a')]);
    expect(done.statuses['a'], Immich2DownloadStatus.failed);
  });

  test('recovery fingerprints a new gallery copy before publishing a completed task', () async {
    unawaited(sut.download([item('a')], automatic: true));
    await pumpEventQueue();
    final task = transport.task('immich2_a');
    await File(await transport.filePath(task)).writeAsString('bytes of a');
    transport.leftovers.add(task);
    final restarted = Immich2DownloadService(
      db: ctx.db,
      nativeSyncApi: native,
      transport: transport,
      saver: saver,
      ownerId: () => signedIn ? owner : null,
      serverEndpoint: () => server,
      refreshGallery: () async {
        await ctx.newLocalAsset(checksum: fingerprint('a'));
        return true;
      },
      localSync: () async {},
      freeBytes: () async => null,
    );
    await restarted.ready;
    expect(saver.saves, isEmpty);
    expect(transport.deleted, ['immich2_a']);
    expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('space for a shared missing motion part excludes both existing stills', () async {
    for (final id in ['a', 'b']) {
      await ctx.newLocalAsset(id: id, checksum: fingerprint(id));
    }
    await motionAsset('motion', owner, .hidden);
    await ctx.db
        .into(ctx.db.remoteExifEntity)
        .insert(const RemoteExifEntityCompanion(assetId: Value('motion'), fileSize: Value(200)));
    freeBytes = 20;
    await expectLater(
      sut.checkSpace([item('a', fileSize: 2, livePhotoVideoId: 'motion')]),
      throwsA(isA<Immich2NotEnoughSpaceException>().having((e) => e.neededBytes, 'required', 400)),
    );
    freeBytes = 400;
    await sut.checkSpace([
      for (final id in ['a', 'b']) item(id, fileSize: 500, livePhotoVideoId: 'motion'),
    ]);
    expect(transport.queued, isEmpty);
  });

  test('active completion refreshes a still unindexed copy before saving', () async {
    final result = sut.download([item('a')], automatic: true);
    await pumpEventQueue();
    refresh = () async {
      await ctx.newLocalAsset(checksum: fingerprint('a'));
      return true;
    };
    await transport.complete('immich2_a');
    expect((await result).statuses['a'], Immich2DownloadStatus.saved);
    expect(saver.saves, isEmpty);
  });

  test('a malformed asset id cannot choose a temporary folder or overwrite a sibling file', () async {
    const id = '../other';
    final sibling = await Directory('${dir.path}/other').create();
    final sentinel = await File('${sibling.path}/photo.jpg').writeAsString('untouched');
    final pending = sut.download([item(id, name: 'photo.jpg')]);
    await pumpEventQueue();
    final task = transport.queued.single;
    expect(task.directory, matches(r'^immich2_server_to_phone/[0-9a-f-]{36}$'));
    final file = File(await transport.filePath(task));
    await file.writeAsString('bytes of $id');
    phoneHashes['local-1'] = fingerprint(id);
    transport.end(task.taskId, TaskStatus.complete);
    expect((await pending).count, 1);
    expect(await sentinel.readAsString(), 'untouched');
    expect(file.existsSync(), isFalse);
  });

  for (final scenario in ['traversal', 'symlink', 'wrong base', 'signed out']) {
    test('recovery leaves an unrelated sentinel untouched ($scenario)', () async {
      final items = [item('a')];
      final pending = sut.download(items);
      await pumpEventQueue();
      final task = transport.queued.single;
      sut.markInterrupted(items);
      await pending;
      await Directory('${dir.path}/$kImmich2DownloadGroup').create();
      final folder = scenario == 'wrong base' ? task.directory : 'other';
      final sibling = await Directory('${dir.path}/$folder').create();
      final sentinel = await File('${sibling.path}/a.jpg').writeAsString('bytes of a');
      if (scenario == 'symlink') {
        await Link('${dir.path}/${task.directory}').create(sibling.path);
        transport.leftovers.add(task);
      } else if (scenario == 'wrong base') {
        transport.leftovers.add(task.copyWith(baseDirectory: BaseDirectory.applicationDocuments));
      } else {
        signedIn = scenario != 'signed out';
        transport.leftovers.add(task.copyWith(directory: '$kImmich2DownloadGroup/../other'));
      }
      var scanned = false;
      refresh = () async {
        scanned = true;
        return true;
      };
      await sut.recoverLeftovers();
      expect(scanned, isFalse);
      expect(saver.saves, isEmpty);
      expect(await sentinel.readAsString(), 'bytes of a');
      expect(transport.deleted, [task.taskId]);
    });
  }

  test('construction failure releases earlier tasks and invalid names stay in the temporary folder', () async {
    rejectUrl = true;
    await expectLater(sut.download([item('a'), item('b')]), throwsStateError);
    expect(transport.queued, isEmpty);
    rejectUrl = false;
    final result = sut.download([item('a'), item('b', name: r'bad\name.jpg')]);
    await pumpEventQueue();
    expect(transport.queued.map((task) => task.filename), ['a.jpg', 'bad_name.jpg']);
    transport.end('immich2_a', TaskStatus.failed);
    transport.end('immich2_b', TaskStatus.failed);
    expect((await result).statuses, hasLength(2));
  });

  test('a missing still does not authorize an archived or foreign motion asset', () async {
    final other = (await ctx.newUser()).id;
    await motionAsset('archived', owner, .archive);
    await motionAsset('foreign', other, .hidden);
    final result = sut.download([
      item('a', livePhotoVideoId: 'archived'),
      item('b', livePhotoVideoId: 'foreign'),
    ], automatic: true);
    await pumpEventQueue();
    expect(transport.queued.map((task) => task.taskId), ['immich2_a', 'immich2_b']);
    transport.end('immich2_a', TaskStatus.failed);
    transport.end('immich2_b', TaskStatus.failed);
    await result;
  });

  test('not enough space: throws before anything is queued', () async {
    freeBytes = 1000;
    await expectLater(
      sut.download([item('a', fileSize: 400), item('b', fileSize: 500)]),
      throwsA(
        isA<Immich2NotEnoughSpaceException>()
            .having((e) => e.neededBytes, 'needed', 1400) // both files, plus the larger one's temporary copy
            .having((e) => e.freeBytes, 'free', 1000),
      ),
    );
    expect(transport.queued, isEmpty);
    await expectLater(
      sut.checkSpace([item('a', fileSize: 400), item('b', fileSize: 500)]),
      throwsA(isA<Immich2NotEnoughSpaceException>()),
    );
    await sut.checkSpace([item('a', fileSize: 400)]);
    expect(transport.queued, isEmpty, reason: 'checkSpace queues nothing');

    freeBytes = 1400;
    unawaited(sut.download([item('a', fileSize: 400), item('b', fileSize: 500)]));
    await pumpEventQueue();
    expect(transport.queued, hasLength(2));
  });

  test(
    'a live photo downloads its still and its video into the same folder, verified against both checksums',
    () async {
      await motionAsset('motion', owner, .hidden);
      final result = sut.download([item('live', livePhotoVideoId: 'motion', name: 'IMG_1.HEIC')]);
      await pumpEventQueue();

      expect(transport.queued.map((task) => task.taskId), ['immich2_live', 'immich2_live_motion']);
      final motion = transport.task('immich2_live_motion');
      expect(motion.url, 'https://server/assets/motion/original?edited=false');
      expect(motion.filename, 'remote_motion.jpg', reason: "the motion part's own server name");

      phoneHashes.addAll({'local-1': fingerprint('live'), 'local-2': fingerprint('motion')});
      await transport.complete('immich2_live');
      await pumpEventQueue();
      await transport.complete('immich2_live_motion');
      final done = await result;

      expect(saver.saves.map((save) => (save.relativePath, save.isVideo)), [('DCIM', false), ('DCIM', true)]);
      expect(done.statuses['live'], Immich2DownloadStatus.saved);
      expect(done.count, 1);
    },
  );

  test('two stills share one motion transfer and an overlapping legacy completion saves it only once', () async {
    await motionAsset('motion', owner, .hidden);
    // The legacy completion has no batch, so its work outlives the result: hold it until teardown.
    final legacyCleanup = transport.holds['immich2_b_motion'] = _Hold();
    addTearDown(legacyCleanup.release.complete);
    final result = sut.download([item('a', livePhotoVideoId: 'motion'), item('b', livePhotoVideoId: 'motion')]);
    await pumpEventQueue();
    expect(transport.queued.map((task) => task.taskId), ['immich2_a', 'immich2_a_motion', 'immich2_b']);
    phoneHashes.addAll({'local-1': fingerprint('a'), 'local-2': fingerprint('b'), 'local-3': fingerprint('motion')});
    await transport.complete('immich2_a');
    await pumpEventQueue();
    await transport.complete('immich2_b');
    await pumpEventQueue();
    final motion = transport.task('immich2_a_motion');
    final legacy = motion.copyWith(
      taskId: 'immich2_b_motion',
      directory: '$kImmich2DownloadGroup/aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
    );
    for (final task in [motion, legacy]) {
      await File(await transport.filePath(task)).writeAsString('bytes of motion');
    }
    transport.onStatus(TaskStatusUpdate(motion, TaskStatus.complete));
    transport.onStatus(TaskStatusUpdate(legacy, TaskStatus.complete));
    final done = await result;
    // The legacy copy's temporary file is deleted before its record cleanup.
    await legacyCleanup.reached.future;
    expect(done.statuses, {'a': Immich2DownloadStatus.saved, 'b': Immich2DownloadStatus.saved});
    expect(done.count, 2);
    expect(saver.saves.where((save) => save.isVideo), hasLength(1));
    expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('a shared motion failure reaches both stills across simultaneous batches', () async {
    await motionAsset('motion', owner, .hidden);
    await ctx.newLocalAsset(checksum: fingerprint('a'));
    await ctx.newLocalAsset(checksum: fingerprint('b'));
    final first = sut.download([item('a', livePhotoVideoId: 'motion')]);
    await pumpEventQueue();
    final second = sut.download([item('b', livePhotoVideoId: 'motion')]);
    await pumpEventQueue();
    expect(transport.queued.single.taskId, 'immich2_a_motion');
    transport.end('immich2_a_motion', TaskStatus.failed);
    expect((await first).statuses['a'], Immich2DownloadStatus.failed);
    expect((await second).statuses['b'], Immich2DownloadStatus.failed);
    expect(saver.saves, isEmpty);
  });

  test('a live photo whose video failed is not counted as saved', () async {
    await motionAsset('motion', owner, .hidden);
    final result = sut.download([item('live', livePhotoVideoId: 'motion')]);
    await pumpEventQueue();
    phoneHashes['local-1'] = fingerprint('live');
    await transport.complete('immich2_live');
    transport.end('immich2_live_motion', TaskStatus.failed);
    final done = await result;
    expect(done.statuses['live'], Immich2DownloadStatus.failed);
  });

  test('an Android motion photo (.MP) downloads only the still, as upstream does', () async {
    await motionAsset('motion', owner, .hidden);
    unawaited(sut.download([item('mp', livePhotoVideoId: 'motion', name: 'PXL_1.MP.jpg')]));
    await pumpEventQueue();
    expect(transport.queued.map((task) => task.taskId), ['immich2_mp']);
  });

  test('a stale selection skips a renamed local copy without a network transfer', () async {
    await ctx.newLocalAsset(checksum: fingerprint('a'), name: 'renamed.jpg');
    final result = sut.download([item('a'), item('b')]);
    await pumpEventQueue();
    expect(transport.queued.map((task) => task.taskId), ['immich2_b']);
    transport.end('immich2_b', TaskStatus.failed);
    expect((await result).count, 0);
  });

  test('a truncated download never reaches the gallery and retry can save it', () async {
    final result = sut.download([item('a')]);
    await pumpEventQueue();
    final task = transport.task('immich2_a');
    activity.onTaskProgress!(TaskProgressUpdate(task, 0.5));
    await File(await transport.filePath(task)).writeAsString('bytes');
    transport.end(task.taskId, TaskStatus.complete);
    expect((await result).statuses['a'], Immich2DownloadStatus.differs);
    expect(emitted, [TaskStatus.failed]);
    expect(activityStatus(), TaskStatus.failed);
    expect(saver.saves, isEmpty);
    final retry = sut.download([item('a')]);
    await pumpEventQueue();
    phoneHashes['local-1'] = fingerprint('a');
    await transport.complete(task.taskId);
    expect((await retry).count, 1);
    expect(emitted, [TaskStatus.failed, TaskStatus.complete]);
    expect(activityStatus(), TaskStatus.complete);
    expect(saver.saves, hasLength(1));
  });

  test('unreadable unrelated media blocks automatic saves but allows an informed manual download', () async {
    await ctx.newLocalAsset(id: 'unrelated', checksumOption: const Option.none());
    final auto = sut.download([item('a')], automatic: true);
    await pumpEventQueue();
    await transport.complete('immich2_a');
    expect((await auto).statuses['a'], Immich2DownloadStatus.failed);
    expect(saver.saves, isEmpty);
    phoneHashes['local-1'] = fingerprint('a');
    final manual = sut.download([item('a')]);
    await pumpEventQueue();
    await transport.complete('immich2_a');
    expect((await manual).count, 1);
    expect(saver.saves, hasLength(1));
  });

  test('a native motion transfer survives lost waiters under a different still ID', () async {
    await motionAsset('motion', owner, .hidden);
    await ctx.newLocalAsset(checksum: fingerprint('a'));
    await ctx.newLocalAsset(checksum: fingerprint('b'));
    final items = [item('a', livePhotoVideoId: 'motion')];
    final first = sut.download(items);
    await pumpEventQueue();
    transport.nativeTasks.add(transport.queued.single);
    sut.markInterrupted(items);
    await first;
    final retry = await sut.download([item('b', livePhotoVideoId: 'motion')]);
    expect(retry.statuses['b'], Immich2DownloadStatus.cancelled);
    expect(transport.queued, hasLength(1));
  });

  test('restart leaves an active native transfer alone', () async {
    transport.active.add('immich2_a');
    final result = await sut.download([item('a')]);
    expect(result.count, 0);
    expect(transport.queued, isEmpty);
  });

  test('retry downloads only the missing part of a live photo', () async {
    await ctx.newLocalAsset(checksum: fingerprint('live'));
    await motionAsset('motion', owner, .hidden);
    final result = sut.download([item('live', livePhotoVideoId: 'motion')]);
    await pumpEventQueue();
    expect(transport.queued.single.taskId, 'immich2_live_motion');
    phoneHashes['local-1'] = fingerprint('motion');
    await transport.complete('immich2_live_motion');
    expect((await result).count, 1);
  });

  test('a copy indexed during transfer prevents a second save', () async {
    final result = sut.download([item('a')]);
    await pumpEventQueue();
    await ctx.newLocalAsset(checksum: fingerprint('a'));
    await transport.complete('immich2_a');
    final done = await result;
    expect(done.statuses['a'], Immich2DownloadStatus.saved);
    expect((done.count, done.albums), (0, 0));
    expect(saver.saves, isEmpty);
    expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  for (final photos in [true, false]) {
    test('live photo queue preserves separate Wi-Fi rules (still Wi-Fi only: $photos)', () async {
      await motionAsset('motion', owner, .hidden);
      final result = sut.download(
        [item('live', livePhotoVideoId: 'motion')],
        automatic: true,
        wifiPhotos: photos,
        wifiVideos: !photos,
      );
      await pumpEventQueue();
      expect(transport.queued.map((task) => task.requiresWiFi), [photos, !photos]);
      for (final task in transport.queued) {
        transport.end(task.taskId, TaskStatus.failed);
      }
      await result;
    });
  }

  test('stopping during activeTasks leaves no queued task or waiter behind', () async {
    final started = Completer<void>();
    final gate = Completer<Set<String>>();
    transport.readActive = () {
      started.complete();
      return gate.future;
    };
    var stopped = false;
    final result = sut.download([item('a')], automatic: true, stopped: () => stopped);
    await started.future;
    stopped = true;
    gate.complete({});
    expect((await result).statuses['a'], Immich2DownloadStatus.cancelled);
    expect(transport.queued, isEmpty);

    transport.readActive = null;
    final retry = sut.download([item('a')], automatic: true);
    await pumpEventQueue();
    expect(transport.queued.single.taskId, 'immich2_a');
    phoneHashes['local-1'] = fingerprint('a');
    await transport.complete('immich2_a');
    expect((await retry).count, 1);
  });

  test('a lost callback does not block retry once Android releases the task', () async {
    final items = [item('a')];
    final result = sut.download(items, automatic: true);
    await pumpEventQueue();
    expect(transport.queued, hasLength(1));
    transport.active.add('immich2_a');
    sut.markInterrupted(items);
    expect((await result).statuses['a'], Immich2DownloadStatus.failed);
    await sut.download(items, automatic: true);
    expect(transport.queued, hasLength(1));
    transport.active.clear();
    final retry = sut.download(items, automatic: true);
    await pumpEventQueue();
    expect(transport.queued, hasLength(2));
    phoneHashes['local-1'] = fingerprint('a');
    await transport.complete('immich2_a');
    expect((await retry).count, 1);
    expect(saver.saves, hasLength(1));
  });

  test('fresh manual scan repairs only the motion after a saved motion mismatch', () async {
    final repo = Immich2MissingAssetsRepository(ctx.db);
    await motionAsset('motion', owner, .hidden);
    await ctx.newRemoteAsset(id: 'live', ownerId: owner, checksum: fingerprint('live'), livePhotoVideoId: 'motion');
    await (ctx.db.update(
      ctx.db.remoteAssetEntity,
    )..where((t) => t.id.equals('live'))).write(const RemoteAssetEntityCompanion(libraryId: Value(null)));
    final album = await ctx.newRemoteAlbum(ownerId: owner);
    await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: 'live');
    final first = sut.download((await repo.getAlbumPlan(owner, {album.id})).missing, automatic: true);
    await pumpEventQueue();
    phoneHashes.addAll({'local-1': fingerprint('live'), 'local-2': 'unexpected'});
    await transport.complete('immich2_live');
    await transport.complete('immich2_live_motion');
    expect((await first).statuses['live'], Immich2DownloadStatus.savedMismatch);
    final blocked = await sut.download((await repo.getAlbumPlan(owner, {album.id})).missing, automatic: true);
    expect(blocked.statuses['live'], Immich2DownloadStatus.savedMismatch);
    expect(transport.queued, hasLength(2));

    final scan = await repo.getMissing(owner);
    expect(scan.single.id, 'live');
    final retry = sut.download(scan);
    await pumpEventQueue();
    expect(transport.queued.skip(2).map((task) => task.taskId), ['immich2_live_motion']);
    phoneHashes['local-3'] = fingerprint('motion');
    await transport.complete('immich2_live_motion');
    expect((await retry).count, 1);
    expect(saver.saves.map((save) => save.isVideo), [false, true, true]);
    expect(await localChecksum('local-1'), fingerprint('live'));
    expect(await localChecksum('local-2'), 'unexpected');
    expect(await localChecksum('local-3'), fingerprint('motion'));
    expect(await repo.getMissing(owner), isEmpty);
    expect((await repo.getAlbumPlan(owner, {album.id})).missing, isEmpty);
  });

  test('a saved mismatch blocks automatic retry even across restart and recovery, but allows manual repair', () async {
    final result = sut.download([item('a')], automatic: true);
    await pumpEventQueue();
    phoneHashes['local-1'] = 'unexpected';
    await transport.complete('immich2_a');
    expect((await result).statuses['a'], Immich2DownloadStatus.savedMismatch);
    final task = transport.queued.single;
    await File(await transport.filePath(task)).writeAsString('bytes of a');
    transport.leftovers.add(task);
    final restarted = Immich2DownloadService(
      ownerId: () => signedIn ? owner : null,
      serverEndpoint: () => server,
      refreshGallery: () async => true,
      db: ctx.db,
      nativeSyncApi: native,
      transport: transport,
      saver: saver,
      localSync: () async {
        await ctx.newLocalAsset(id: 'local-2', checksumOption: const Option.none());
      },
      freeBytes: () async => null,
      originalUrl: (id) => 'https://server/$id',
      headers: () => const {},
    );
    final blocked = await restarted.download([item('a')], automatic: true);
    expect(blocked.statuses['a'], Immich2DownloadStatus.savedMismatch);
    expect(transport.queued, hasLength(1));
    expect(saver.saves, hasLength(1));
    final manual = restarted.download([item('a')]);
    await pumpEventQueue();
    phoneHashes['local-2'] = fingerprint('a');
    await transport.complete('immich2_a');
    expect((await manual).count, 1);
  });

  test('a second Download of an item still in flight waits for the same task', () async {
    final first = sut.download([item('a')]);
    await pumpEventQueue();
    final second = sut.download([item('a'), item('b')]);
    await pumpEventQueue();
    expect(transport.queued.map((task) => task.taskId), ['immich2_a', 'immich2_b']);

    phoneHashes.addAll({'local-1': fingerprint('a'), 'local-2': fingerprint('b')});
    await transport.complete('immich2_a');
    await transport.complete('immich2_b');
    expect((await first).statuses, {'a': Immich2DownloadStatus.saved});
    expect((await second).statuses, {'a': Immich2DownloadStatus.saved, 'b': Immich2DownloadStatus.saved});
    expect(saver.saves, hasLength(2), reason: 'saved once');
  });

  test('recovery keeps the same login when the active network endpoint changes', () async {
    endpoint = 'https://local';
    final items = [item('a')];
    final pending = sut.download(items);
    await pumpEventQueue();
    final task = transport.queued.single;
    expect(task.url, startsWith('https://local/'));
    await File(await transport.filePath(task)).writeAsString('bytes of a');
    sut.markInterrupted(items);
    await pending;
    endpoint = server;
    transport.leftovers.add(task);
    await sut.recoverLeftovers();
    expect(saver.saves, hasLength(1));
    expect(transport.queued, hasLength(1));
  });

  for (final change in ['other user', 'other server', 'legacy task']) {
    test('recovery discards temporary bytes from a different or unknown account ($change)', () async {
      final items = [item('a')];
      final pending = sut.download(items);
      await pumpEventQueue();
      final task = transport.queued.single;
      await File(await transport.filePath(task)).writeAsString('bytes of a');
      sut.markInterrupted(items);
      await pending;
      final metadata = jsonDecode(task.metaData) as Map<String, dynamic>;
      switch (change) {
        case 'other user':
          owner = 'another-user';
        case 'other server':
          server = 'https://other-server';
        case 'legacy task':
          metadata.remove('account');
      }
      transport.leftovers.add(task.copyWith(metaData: jsonEncode(metadata)));
      await sut.recoverLeftovers();
      expect(saver.saves, isEmpty);
      expect(transport.deleted, ['immich2_a']);
      expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
    });
  }

  test('logout while verifying an active download prevents gallery publication', () async {
    final pending = sut.download([item('a')]);
    await pumpEventQueue();
    refresh = () async {
      signedIn = false;
      return true;
    };
    await transport.complete('immich2_a');
    expect((await pending).statuses['a'], Immich2DownloadStatus.cancelled);
    expect(saver.saves, isEmpty);
    expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('changing accounts during queue preparation abandons the selection', () async {
    transport.readActive = () async {
      owner = 'another-user';
      return {};
    };
    final result = await sut.download([item('a')]);
    expect(result.statuses['a'], Immich2DownloadStatus.cancelled);
    expect(transport.queued, isEmpty);
  });

  test('signed-in sync recovers a completed automatic task once with no selection and the switch off', () async {
    unawaited(sut.download([item('a')], automatic: true));
    await pumpEventQueue();
    final task = transport.queued.single;
    final file = await File(await transport.filePath(task)).writeAsString('bytes of a');
    transport.leftovers.add(task);
    phoneHashes['local-1'] = fingerprint('a');
    final access = _GalleryAccess();
    var permission = DevicePermissionStatus.denied;
    when(access.galleryStatus).thenAnswer((_) async => permission);
    var scans = 0;
    var covered = false;
    final app = ProviderContainer(
      overrides: [
        driftProvider.overrideWithValue(ctx.db),
        galleryPermissionServiceProvider.overrideWithValue(access),
        albumSyncProvider.overrideWith((ref) => AlbumSync(ref, owner)),
        immich2DownloadServiceProvider.overrideWith(
          (ref) => Immich2DownloadService(
            ownerId: () => owner,
            serverEndpoint: () => server,
            refreshGallery: () async {
              scans++;
              return covered;
            },
            headers: () => {},
            db: ctx.db,
            nativeSyncApi: native,
            transport: transport,
            saver: saver,
            localSync: () async {
              await ctx.newLocalAsset(id: 'local-1', checksumOption: const Option.none());
            },
            freeBytes: () async => null,
          ),
        ),
      ],
    );
    addTearDown(app.dispose);
    final sync = app.read(albumSyncProvider.notifier);
    expect(await sync.afterSync(), isFalse);
    expect(scans, 0);
    expect(file.existsSync(), isTrue);
    expect(transport.deleted, isEmpty);
    permission = DevicePermissionStatus.granted;
    expect(await sync.afterSync(), isTrue);
    expect(scans, 4);
    expect(await file.readAsString(), 'bytes of a');
    expect(saver.saves, isEmpty);
    expect(transport.deleted, isEmpty);
    transport.end(task.taskId, TaskStatus.complete);
    final downloads = app.read(immich2DownloadServiceProvider);
    final retry = downloads.ready;
    expect(downloads.ready, same(retry));
    final duplicate = await downloads.download([item('a')], automatic: true);
    await retry;
    expect(duplicate.statuses['a'], Immich2DownloadStatus.cancelled);
    expect(transport.queued, hasLength(1));
    expect(transport.deleted, isEmpty);
    final previousScans = scans;
    covered = true;
    expect(await sync.afterSync(), isFalse);
    expect(await sync.afterSync(), isFalse);
    expect(app.read(albumSyncProvider).selected, isEmpty);
    expect(app.read(albumSyncProvider).enabled, isFalse);
    expect(scans, previousScans + 1);
    expect(transport.queued, hasLength(1));
    expect(transport.deleted, [task.taskId]);
    expect(saver.saves.single.relativePath, 'DCIM');
    expect(await localChecksum('local-1'), fingerprint('a'));
    expect(file.existsSync(), isFalse);
  });

  test(
    'downloads that finished while the app was closed are saved, checked and fingerprinted on the next start',
    () async {
      // Queue one so its task (with its metadata) exists, then lose the in-memory state, as a restart does.
      unawaited(sut.download([item('a')]));
      await pumpEventQueue();
      final task = transport.task('immich2_a');
      await File(await transport.filePath(task)).writeAsString('bytes of a');
      transport.leftovers.add(task);
      final restarted = Immich2DownloadService(
        ownerId: () => signedIn ? owner : null,
        serverEndpoint: () => server,
        refreshGallery: () async => true,
        db: ctx.db,
        nativeSyncApi: native,
        transport: transport,
        saver: saver,
        localSync: () async {
          localSyncs++;
          await ctx.newLocalAsset(id: 'local-1', checksumOption: const Option.none());
        },
        freeBytes: () async => null,
        originalUrl: (id) => id,
        headers: () => const {},
      );
      phoneHashes['local-1'] = fingerprint('a');

      await restarted.recoverLeftovers();

      expect(saver.saves.single.relativePath, 'DCIM');
      expect(transport.deleted, ['immich2_a']);
      expect(await localChecksum('local-1'), fingerprint('a'));
      expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
    },
  );

  test('a downloaded copy in an album selected for backup is never a backup candidate (§6)', () async {
    await ctx.newRemoteAsset(id: 'a', checksum: fingerprint('a'), ownerId: owner);
    final result = sut.download([item('a')]);
    await pumpEventQueue();
    phoneHashes['local-1'] = fingerprint('a');
    await transport.complete('immich2_a');
    await result;

    // The user then selects the DCIM album for backup.
    final album = await ctx.newLocalAlbum(backupSelection: BackupSelection.selected);
    await ctx.newLocalAlbumAsset(albumId: album.id, assetId: 'local-1');
    expect(await BackupRepository(ctx.db).getCandidates(owner), isEmpty);
  });
}
