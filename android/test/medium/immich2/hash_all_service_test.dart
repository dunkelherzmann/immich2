// Immich²: Server → phone, hashing every phone photo with no checksum, in every album (docs/design/two-way-sync.md §3).
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/album/local_album.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/hash_all.service.dart';
import 'package:immich_mobile/infrastructure/repositories/backup.repository.dart';
import 'package:immich_mobile/platform/native_sync_api.g.dart';
import 'package:immich_mobile/utils/option.dart';
import 'package:mocktail/mocktail.dart';

import '../../service.mocks.dart';
import '../repository_context.dart';

void main() {
  late MediumRepositoryContext ctx;
  late MockNativeSyncApi native;
  late Immich2HashAllService sut;

  setUp(() {
    ctx = MediumRepositoryContext();
    native = MockNativeSyncApi();
    when(() => native.cancelHashing()).thenAnswer((_) async {});
    sut = Immich2HashAllService(db: ctx.db, nativeSyncApi: native, batchSize: 2);
  });

  tearDown(() async {
    await ctx.dispose();
  });

  /// The native hasher: 'sha-<id>' for each id, except the ids in [unreadable].
  void hasher({Set<String> unreadable = const {}}) {
    when(() => native.hashAssets(any(), allowNetworkAccess: any(named: 'allowNetworkAccess'))).thenAnswer((inv) async {
      final ids = inv.positionalArguments.first as List<String>;
      return [
        for (final id in ids)
          unreadable.contains(id)
              ? HashResult(assetId: id, error: 'not found')
              : HashResult(assetId: id, hash: 'sha-$id'),
      ];
    });
  }

  Future<String?> checksumOf(String id) async =>
      (await (ctx.db.select(ctx.db.localAssetEntity)..where((t) => t.id.equals(id))).getSingle()).checksum;

  test('hashes every unhashed phone photo, in any album, and reports progress', () async {
    final backupAlbum = await ctx.newLocalAlbum(backupSelection: BackupSelection.selected);
    final otherAlbum = await ctx.newLocalAlbum(backupSelection: BackupSelection.none);
    final excludedAlbum = await ctx.newLocalAlbum(backupSelection: BackupSelection.excluded);
    final a = await ctx.newLocalAsset(id: 'a', checksumOption: const Option.none(), createdAt: DateTime.utc(2025, 3));
    final b = await ctx.newLocalAsset(id: 'b', checksumOption: const Option.none(), createdAt: DateTime.utc(2025, 2));
    final c = await ctx.newLocalAsset(id: 'c', checksumOption: const Option.none(), createdAt: DateTime.utc(2025, 1));
    final done = await ctx.newLocalAsset(id: 'done', checksum: 'already');
    await ctx.newLocalAlbumAsset(albumId: backupAlbum.id, assetId: a.id);
    await ctx.newLocalAlbumAsset(albumId: otherAlbum.id, assetId: b.id);
    await ctx.newLocalAlbumAsset(albumId: excludedAlbum.id, assetId: c.id);
    await ctx.newLocalAlbumAsset(albumId: otherAlbum.id, assetId: done.id);
    hasher(unreadable: {'b'});

    final events = await sut.hashAll().toList();

    expect(events, const [
      HashAllProgress(total: 3, processed: 0, failed: 0),
      HashAllProgress(total: 3, processed: 2, failed: 1),
      HashAllProgress(total: 3, processed: 3, failed: 1),
    ]);
    expect(events.last.isDone, isTrue);
    expect(await checksumOf('a'), 'sha-a');
    expect(await checksumOf('b'), isNull, reason: 'an unreadable file keeps no checksum');
    expect(await checksumOf('c'), 'sha-c');
    expect(await checksumOf('done'), 'already');

    // Newest first, never over the network, the already-hashed photo left alone.
    verify(() => native.hashAssets(['a', 'b'], allowNetworkAccess: false)).called(1);
    verify(() => native.hashAssets(['c'], allowNetworkAccess: false)).called(1);
    verifyNever(() => native.cancelHashing());
  });

  test('never changes which albums are backed up, so no new backup candidates appear', () async {
    final user = await ctx.newUser();
    final notBackedUp = await ctx.newLocalAlbum(backupSelection: BackupSelection.none);
    final asset = await ctx.newLocalAsset(checksumOption: const Option.none());
    await ctx.newLocalAlbumAsset(albumId: notBackedUp.id, assetId: asset.id);
    hasher();

    await sut.hashAll().drain<void>();

    final album = await (ctx.db.select(ctx.db.localAlbumEntity)..where((t) => t.id.equals(notBackedUp.id))).getSingle();
    expect(album.backupSelection, BackupSelection.none);
    expect(await BackupRepository(ctx.db).getCandidates(user.id), isEmpty);
  });

  test('nothing to hash: one event, already done, no native call', () async {
    await ctx.newLocalAsset(checksum: 'x');
    hasher();

    final events = await sut.hashAll().toList();

    expect(events, const [HashAllProgress(total: 0, processed: 0, failed: 0)]);
    expect(events.single.isDone, isTrue);
    verifyNever(() => native.hashAssets(any(), allowNetworkAccess: any(named: 'allowNetworkAccess')));
  });

  test('cancelling stops before the next batch and cancels the native hasher; hashed work stays', () async {
    final days = {'a': 4, 'b': 3, 'c': 2, 'd': 1};
    for (final MapEntry(key: id, value: day) in days.entries) {
      await ctx.newLocalAsset(id: id, checksumOption: const Option.none(), createdAt: DateTime.utc(2025, 1, day));
    }
    hasher();

    final events = <HashAllProgress>[];
    late StreamSubscription<HashAllProgress> sub;
    final stopped = Completer<void>();
    sub = sut.hashAll().listen((event) {
      events.add(event);
      if (event.processed == 2) {
        unawaited(sub.cancel().then((_) => stopped.complete()));
      }
    });
    await stopped.future;
    await pumpEventQueue();

    expect(events.map((e) => e.processed), [0, 2]);
    verify(() => native.cancelHashing()).called(1);
    verify(() => native.hashAssets(any(), allowNetworkAccess: false)).called(1);
    final hashed = await (ctx.db.select(ctx.db.localAssetEntity)..where((t) => t.checksum.isNotNull())).get();
    expect(hashed, hasLength(2));
  });

  test('cancelling on the last (isDone) event does not stop the native hasher', () async {
    await ctx.newLocalAsset(checksumOption: const Option.none());
    hasher();

    late StreamSubscription<HashAllProgress> sub;
    final stopped = Completer<void>();
    sub = sut.hashAll().listen((event) {
      if (event.isDone) {
        unawaited(sub.cancel().then((_) => stopped.complete()));
      }
    });
    await stopped.future;
    await pumpEventQueue();

    verifyNever(() => native.cancelHashing());
  });

  test('stopped by the platform: the stream closes without isDone', () async {
    await ctx.newLocalAsset(checksumOption: const Option.none());
    when(
      () => native.hashAssets(any(), allowNetworkAccess: any(named: 'allowNetworkAccess')),
    ).thenThrow(PlatformException(code: 'HASH_CANCELLED'));

    final events = await sut.hashAll().toList();

    expect(events, const [HashAllProgress(total: 1, processed: 0, failed: 0)]);
    expect(events.last.isDone, isFalse);
  });

  test('another native error ends the stream with that error', () async {
    await ctx.newLocalAsset(checksumOption: const Option.none());
    when(
      () => native.hashAssets(any(), allowNetworkAccess: any(named: 'allowNetworkAccess')),
    ).thenThrow(PlatformException(code: 'IO'));

    expect(
      sut.hashAll(),
      emitsInOrder([
        const HashAllProgress(total: 1, processed: 0, failed: 0),
        emitsError(isA<PlatformException>()),
        emitsDone,
      ]),
    );
  });
}
