// Immich²: Server → phone downloads: where each file lands, its taken date, the fingerprint check, and how each item
// ends (docs/design/two-way-sync.md §4-5, SPECIFICATION.md §3.5, §3.7).
import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/album/local_album.model.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/download.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/download_paths.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';
import 'package:immich_mobile/infrastructure/repositories/backup.repository.dart';
import 'package:immich_mobile/platform/native_sync_api.g.dart';
import 'package:immich_mobile/utils/option.dart';
import 'package:mocktail/mocktail.dart';

import '../../service.mocks.dart';
import '../repository_context.dart';

/// background_downloader stand-in: keeps what was queued; the test ends each task by hand.
class _FakeTransport implements Immich2DownloadTransport {
  late void Function(TaskStatusUpdate) onStatus;
  final queued = <DownloadTask>[];
  final deleted = <String>[];
  final leftovers = <Task>[];
  final Directory dir;
  bool refuse = false;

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
  Future<List<Task>> completedTasks() async => leftovers;

  @override
  Future<void> deleteRecords(List<String> taskIds) async => deleted.addAll(taskIds);

  @override
  Future<String> filePath(Task task) async => '${dir.path}/${task.taskId}';

  DownloadTask task(String taskId) => queued.firstWhere((task) => task.taskId == taskId);

  /// The download of [taskId] finished: its temporary file exists, then the status arrives.
  Future<void> complete(String taskId) async {
    final task = this.task(taskId);
    await File(await filePath(task)).writeAsString('bytes of $taskId');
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
  int? freeBytes;
  late String owner;

  /// Fingerprint the phone computes for each saved copy, by MediaStore id.
  late Map<String, String> phoneHashes;

  setUpAll(() {
    registerFallbackValue(<String>[]);
  });

  setUp(() async {
    ctx = MediumRepositoryContext();
    owner = (await ctx.newUser()).id;
    native = MockNativeSyncApi();
    dir = await Directory.systemTemp.createTemp('immich2_download_test');
    transport = _FakeTransport(dir);
    saver = _FakeSaver();
    phoneHashes = {};
    localSyncs = 0;
    freeBytes = null;
    when(() => native.hashAssets(any(), allowNetworkAccess: any(named: 'allowNetworkAccess'))).thenAnswer((inv) async {
      final ids = inv.positionalArguments.first as List<String>;
      return [for (final id in ids) HashResult(assetId: id, hash: phoneHashes[id])];
    });
    sut = Immich2DownloadService(
      db: ctx.db,
      nativeSyncApi: native,
      transport: transport,
      saver: saver,
      // Upstream's local sync: every saved copy becomes a local asset, without a checksum yet.
      localSync: () async {
        localSyncs++;
        for (var i = 1; i <= saver.saves.length; i++) {
          final id = 'local-$i';
          final exists = await (ctx.db.select(ctx.db.localAssetEntity)..where((t) => t.id.equals(id))).get();
          if (exists.isEmpty) {
            await ctx.newLocalAsset(id: id, checksumOption: const Option.none());
          }
        }
      },
      freeBytes: () async => freeBytes,
      originalUrl: (id) => 'https://server/assets/$id/original?edited=false',
      headers: () => const {'x-test': '1'},
    );
  });

  tearDown(() async {
    await ctx.dispose();
    await dir.delete(recursive: true);
  });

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
    checksum: 'server-$id',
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

    test('an item in an album goes to DCIM/Immich2/<folder>, one in no album to DCIM/Immich2', () {
      expect(immich2RelativePath('a', {'a': 'Trip'}), 'DCIM/Immich2/Trip');
      expect(immich2RelativePath(null, {'a': 'Trip'}), 'DCIM/Immich2');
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
      expect(taskA.directory, '$kImmich2DownloadGroup/a', reason: 'its own temporary folder');

      for (final id in ['a', 'b', 'c', 'd']) {
        phoneHashes['local-${saver.saves.length + 1}'] = 'server-$id';
        await transport.complete('immich2_$id');
        await pumpEventQueue();
      }
      final done = await result;

      expect(saver.saves.map((save) => save.relativePath), [
        'DCIM/Immich2/Trip',
        'DCIM/Immich2/trip (2)',
        'DCIM/Immich2/Home_Garden',
        'DCIM/Immich2',
      ]);
      expect(saver.saves.first.takenAt, taken);
      expect(saver.saves.map((save) => save.isVideo), [false, false, true, false]);
      expect(saver.saves.every((save) => save.fileExisted), isTrue);
      expect(dir.listSync(), isEmpty, reason: 'temporary files are deleted');
      expect(done.count, 4);
      expect(done.albums, 4);
      expect(done.statuses.values.toSet(), {Immich2DownloadStatus.saved});
      expect(transport.deleted, containsAll(['immich2_a', 'immich2_b', 'immich2_c', 'immich2_d']));
      // After the batch: upstream's local sync ran once, and the new local assets carry the server's checksums.
      expect(localSyncs, 1);
      expect(await localChecksum('local-1'), 'server-a');
      expect(await localChecksum('local-4'), 'server-d');
    },
  );

  test('items in the same folder count as one album', () async {
    final result = sut.download([item('a'), item('b')]);
    await pumpEventQueue();
    phoneHashes.addAll({'local-1': 'server-a', 'local-2': 'server-b'});
    await transport.complete('immich2_a');
    await transport.complete('immich2_b');
    final done = await result;
    expect((done.count, done.albums), (2, 1));
  });

  test('a saved copy whose fingerprint differs is kept and marked differs', () async {
    final result = sut.download([item('a'), item('b')]);
    await pumpEventQueue();
    phoneHashes.addAll({'local-1': 'something else', 'local-2': 'server-b'});
    await transport.complete('immich2_a');
    await transport.complete('immich2_b');
    final done = await result;

    expect(done.statuses, {'a': Immich2DownloadStatus.differs, 'b': Immich2DownloadStatus.saved});
    expect((done.count, done.albums), (1, 1));
    expect(await localChecksum('local-1'), 'something else', reason: 'the file is kept, with its own fingerprint');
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
    phoneHashes.addAll({'local-1': 'server-a', 'local-2': 'server-b', 'local-3': 'server-c'});
    await transport.complete('immich2_a');
    await transport.complete('immich2_b');
    await transport.complete('immich2_c');
    final done = await result;

    expect(done.statuses.values.toSet(), {Immich2DownloadStatus.saved});
    expect(await localChecksum('local-2'), 'server-b');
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
    phoneHashes['local-1'] = 'server-ok';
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
    await transport.complete('immich2_a');
    final done = await result;
    expect(done.statuses['a'], Immich2DownloadStatus.failed);
    expect(localSyncs, 0);
    expect(dir.listSync(), isEmpty);
  });

  test('when the transport refuses a task, that item failed at once', () async {
    transport.refuse = true;
    final done = await sut.download([item('a')]);
    expect(done.statuses['a'], Immich2DownloadStatus.failed);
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
      await ctx.newRemoteAsset(ownerId: owner, id: 'motion', checksum: 'server-motion', visibility: .hidden);
      final result = sut.download([item('live', livePhotoVideoId: 'motion', name: 'IMG_1.HEIC')]);
      await pumpEventQueue();

      expect(transport.queued.map((task) => task.taskId), ['immich2_live', 'immich2_live_motion']);
      final motion = transport.task('immich2_live_motion');
      expect(motion.url, 'https://server/assets/motion/original?edited=false');
      expect(motion.filename, 'remote_motion.jpg', reason: "the motion part's own server name");

      phoneHashes.addAll({'local-1': 'server-live', 'local-2': 'server-motion'});
      await transport.complete('immich2_live');
      await pumpEventQueue();
      await transport.complete('immich2_live_motion');
      final done = await result;

      expect(saver.saves.map((save) => (save.relativePath, save.isVideo)), [
        ('DCIM/Immich2', false),
        ('DCIM/Immich2', true),
      ]);
      expect(done.statuses['live'], Immich2DownloadStatus.saved);
      expect(done.count, 1);
    },
  );

  test('a live photo whose video failed is not counted as saved', () async {
    await ctx.newRemoteAsset(ownerId: owner, id: 'motion', checksum: 'server-motion', visibility: .hidden);
    final result = sut.download([item('live', livePhotoVideoId: 'motion')]);
    await pumpEventQueue();
    phoneHashes['local-1'] = 'server-live';
    await transport.complete('immich2_live');
    transport.end('immich2_live_motion', TaskStatus.failed);
    final done = await result;
    expect(done.statuses['live'], Immich2DownloadStatus.failed);
  });

  test('an Android motion photo (.MP) downloads only the still, as upstream does', () async {
    await ctx.newRemoteAsset(ownerId: owner, id: 'motion', checksum: 'server-motion', visibility: .hidden);
    unawaited(sut.download([item('mp', livePhotoVideoId: 'motion', name: 'PXL_1.MP.jpg')]));
    await pumpEventQueue();
    expect(transport.queued.map((task) => task.taskId), ['immich2_mp']);
  });

  test('a second Download of an item still in flight waits for the same task', () async {
    final first = sut.download([item('a')]);
    await pumpEventQueue();
    final second = sut.download([item('a'), item('b')]);
    await pumpEventQueue();
    expect(transport.queued.map((task) => task.taskId), ['immich2_a', 'immich2_b']);

    phoneHashes.addAll({'local-1': 'server-a', 'local-2': 'server-b'});
    await transport.complete('immich2_a');
    await transport.complete('immich2_b');
    expect((await first).statuses, {'a': Immich2DownloadStatus.saved});
    expect((await second).statuses, {'a': Immich2DownloadStatus.saved, 'b': Immich2DownloadStatus.saved});
    expect(saver.saves, hasLength(2), reason: 'saved once');
  });

  test(
    'downloads that finished while the app was closed are saved, checked and fingerprinted on the next start',
    () async {
      // Queue one so its task (with its metadata) exists, then lose the in-memory state, as a restart does.
      unawaited(sut.download([item('a')]));
      await pumpEventQueue();
      final task = transport.task('immich2_a');
      await File(await transport.filePath(task)).writeAsString('bytes');
      transport.leftovers.add(task);
      final restarted = Immich2DownloadService(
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
      phoneHashes['local-1'] = 'server-a';

      await restarted.recoverLeftovers();

      expect(saver.saves.single.relativePath, 'DCIM/Immich2');
      expect(transport.deleted, ['immich2_a']);
      expect(await localChecksum('local-1'), 'server-a');
      expect(dir.listSync(), isEmpty);
    },
  );

  test('a downloaded copy in an album selected for backup is never a backup candidate (§6)', () async {
    await ctx.newRemoteAsset(id: 'a', checksum: 'server-a', ownerId: owner);
    final result = sut.download([item('a')]);
    await pumpEventQueue();
    phoneHashes['local-1'] = 'server-a';
    await transport.complete('immich2_a');
    await result;

    // The user then selects the DCIM/Immich2 album for backup.
    final album = await ctx.newLocalAlbum(backupSelection: BackupSelection.selected);
    await ctx.newLocalAlbumAsset(albumId: album.id, assetId: 'local-1');
    expect(await BackupRepository(ctx.db).getCandidates(owner), isEmpty);
  });
}
