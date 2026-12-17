// Immich²: Server → phone, the missing-assets query against a drift test database (docs/design/two-way-sync.md §7),
// and the §6 guarantee: what was downloaded is never a backup candidate, with upstream's backup.repository unchanged.
import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/data/db/main/table/local/asset.drift.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.drift.dart';
import 'package:immich_mobile/data/db/main/table/remote/exif.drift.dart';
import 'package:immich_mobile/domain/models/album/local_album.model.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_batch.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_assets.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/backup.repository.dart';
import 'package:immich_mobile/utils/option.dart';

import '../repository_context.dart';

void main() {
  late MediumRepositoryContext ctx;
  late Immich2MissingAssetsRepository sut;
  late String me;
  late String partner;

  setUp(() async {
    ctx = MediumRepositoryContext();
    sut = Immich2MissingAssetsRepository(ctx.db);
    me = (await ctx.newUser()).id;
    partner = (await ctx.newUser()).id;
  });

  tearDown(() async {
    await ctx.dispose();
  });

  /// A server asset; in no external library unless [libraryId] is given (the context's default is a random library).
  Future<RemoteAssetEntityData> remote({
    String? ownerId,
    required String checksum,
    String? name,
    DateTime? createdAt,
    DateTime? deletedAt,
    AssetVisibility? visibility,
    String? libraryId,
    String? livePhotoVideoId,
    AssetType? type,
  }) async {
    final asset = await ctx.newRemoteAsset(
      ownerId: ownerId ?? me,
      checksum: checksum,
      createdAt: createdAt,
      deletedAt: deletedAt,
      visibility: visibility,
      livePhotoVideoId: livePhotoVideoId,
      type: type,
    );
    await (ctx.db.update(ctx.db.remoteAssetEntity)..where((t) => t.id.equals(asset.id))).write(
      RemoteAssetEntityCompanion(libraryId: Value(libraryId), name: Value(name ?? asset.name)),
    );
    return asset;
  }

  Future<List<String>> missingIds({bool includeArchived = false}) async =>
      (await sut.getMissing(me, includeArchived: includeArchived)).map((a) => a.id).toList();

  test('an unbacked phone copy indexed during batch one excludes original thirteen', () async {
    final album = await ctx.newRemoteAlbum(ownerId: me);
    for (var i = 0; i < 13; i++) {
      final item = await remote(checksum: 'item-$i');
      await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: item.id);
    }
    final plan = await sut.getAlbumPlan(me, {album.id});
    final pass = AlbumPass();
    expect(pass.next(plan.missing, wifiPhotos: false, wifiVideos: false), hasLength(12));
    final local = await ctx.newLocalAsset(checksumOption: const Option.none());
    expect(await sut.countUnhashedLocal(), 1);
    final table = ctx.db.localAssetEntity;
    await (ctx.db.update(table)..where((t) => t.id.equals(local.id))).write(
      LocalAssetEntityCompanion(checksum: Value(plan.missing.last.checksum)),
    );
    final refreshed = await sut.getAlbumPlan(me, {album.id});
    expect(pass.next(refreshed.missing, wifiPhotos: false, wifiVideos: false), isEmpty);
  });

  test('selected server albums count unique eligible assets and download to the oldest selected album', () async {
    final other = await ctx.newRemoteAlbum(ownerId: partner);
    final first = await ctx.newRemoteAlbum(ownerId: me, name: 'Trip', createdAt: DateTime.utc(2020));
    final last = await ctx.newRemoteAlbum(ownerId: me, name: 'Trip', createdAt: DateTime.utc(2021));
    final empty = await ctx.newRemoteAlbum(ownerId: me);
    final shared = await remote(checksum: 'need', name: 'same.jpg');
    final present = await remote(checksum: 'here', name: 'same.jpg');
    await ctx.newLocalAsset(checksum: 'here', name: 'renamed.jpg');
    for (final album in [other, first, last]) {
      await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: shared.id);
    }
    for (final asset in [
      present,
      await remote(ownerId: partner, checksum: 'partner'),
      await remote(checksum: 'removed', deletedAt: DateTime.utc(2020)),
      await remote(checksum: 'archive', visibility: AssetVisibility.archive),
      await remote(checksum: 'external', libraryId: 'other'),
    ]) {
      await ctx.newRemoteAlbumAsset(albumId: last.id, assetId: asset.id);
    }
    await remote(checksum: 'loose');
    final none = await sut.getAlbumPlan(me, {});
    expect(none.total, 0);
    expect(none.missing, isEmpty);
    expect({for (final a in none.albums) a.id: a.count}, {empty.id: 0, first.id: 1, last.id: 2});
    final both = await sut.getAlbumPlan(me, {last.id, first.id, other.id});
    expect(both.total, 2);
    expect(both.missing.single.id, shared.id);
    expect(both.missing.single.firstAlbum?.id, first.id);
    expect((await sut.getAlbumPlan(me, {last.id})).missing.single.firstAlbum?.id, last.id);
    expect((await sut.getAlbumPlan(me, {other.id, 'deleted'})).total, 0);
    await ctx.newLocalAsset(checksum: 'need');
    expect((await sut.getAlbumPlan(me, {last.id})).missing, isEmpty);
  });

  test('only uppercase .MP denotes embedded motion in manual and automatic scans', () async {
    final album = await ctx.newRemoteAlbum(ownerId: me);
    final motion = await remote(checksum: 'motion', visibility: AssetVisibility.hidden, type: AssetType.video);
    for (final name in ['shot.mp.jpg', 'shot.MP.jpg']) {
      final still = await remote(checksum: name, name: name, livePhotoVideoId: motion.id, type: AssetType.image);
      await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: still.id);
      await ctx.newLocalAsset(checksum: name);
    }
    expect((await sut.getMissing(me)).single.name, 'shot.mp.jpg');
    expect((await sut.getAlbumPlan(me, {album.id})).missing.single.name, 'shot.mp.jpg');
  });

  for (final existing in ['still', 'motion']) {
    test('cellular rules apply only to the missing live photo part when $existing exists', () async {
      final album = await ctx.newRemoteAlbum(ownerId: me);
      final motion = await remote(checksum: 'motion', visibility: AssetVisibility.hidden, type: AssetType.video);
      final still = await remote(checksum: 'still', livePhotoVideoId: motion.id, type: AssetType.image);
      await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: still.id);
      await ctx.newLocalAsset(checksum: existing);
      final plan = await sut.getAlbumPlan(me, {album.id});
      expect(
        AlbumPass().next(plan.missing, wifiPhotos: existing == 'still', wifiVideos: existing == 'motion'),
        hasLength(1),
      );
      expect(
        AlbumPass().next(plan.missing, wifiPhotos: existing != 'still', wifiVideos: existing != 'motion'),
        isEmpty,
      );
    });
  }

  test('a partial live photo stays in manual and album scans until both fingerprints exist', () async {
    final album = await ctx.newRemoteAlbum(ownerId: me);
    final motion = await remote(checksum: 'motion', visibility: AssetVisibility.hidden, type: AssetType.video);
    final still = await remote(checksum: 'still', livePhotoVideoId: motion.id, type: AssetType.image);
    await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: still.id);
    await ctx.newLocalAsset(checksum: 'still');
    expect((await sut.getAlbumPlan(me, {album.id})).missing.single.id, still.id);
    expect((await sut.getMissing(me)).single.id, still.id);
    await ctx.newLocalAsset(checksum: 'motion');
    expect(await sut.getMissing(me), isEmpty);
    expect((await sut.getAlbumPlan(me, {album.id})).missing, isEmpty);
  });

  group('getMissing: by checksum, never by name', () {
    test('a server asset whose checksum is on the phone is not missing', () async {
      await remote(checksum: 'c1');
      await ctx.newLocalAsset(checksum: 'c1');

      expect(await missingIds(), isEmpty);
    });

    test('a server asset with no copy on the phone is missing', () async {
      final a = await remote(checksum: 'c1');

      expect(await missingIds(), [a.id]);
    });

    test('a renamed copy on the phone counts as present', () async {
      await remote(checksum: 'c1', name: 'IMG_0001.JPG');
      await ctx.newLocalAsset(checksum: 'c1', name: 'holiday-renamed.jpg');

      expect(await missingIds(), isEmpty);
    });

    test('same name, different checksum: the server one is still missing', () async {
      final a = await remote(checksum: 'c1', name: 'IMG_0001.JPG');
      await ctx.newLocalAsset(checksum: 'c2', name: 'IMG_0001.JPG');

      expect(await missingIds(), [a.id]);
    });

    test('an unhashed phone photo hides nothing and is counted', () async {
      final a = await remote(checksum: 'c1');
      await ctx.newLocalAsset(checksumOption: const Option.none());
      await ctx.newLocalAsset(checksumOption: const Option.none());
      await ctx.newLocalAsset(checksum: 'other');

      expect(await missingIds(), [a.id]);
      expect(await sut.countUnhashedLocal(), 2);
    });
  });

  group('getMissing: left out', () {
    test("the server's trash", () async {
      await remote(checksum: 'c1', deletedAt: DateTime(2026));
      expect(await missingIds(), isEmpty);
    });

    test('archived, unless Include archived is on', () async {
      final a = await remote(checksum: 'c1', visibility: AssetVisibility.archive);
      expect(await missingIds(), isEmpty);
      expect(await missingIds(includeArchived: true), [a.id]);
    });

    test('the hidden motion part of a live photo (the still is listed, carrying its id)', () async {
      final motion = await remote(checksum: 'motion', visibility: AssetVisibility.hidden, type: AssetType.video);
      final still = await remote(checksum: 'still', livePhotoVideoId: motion.id);

      final missing = await sut.getMissing(me);
      expect(missing.map((a) => a.id), [still.id]);
      expect(missing.single.livePhotoVideoId, motion.id);
    });

    test('the locked folder, even with Include archived', () async {
      await remote(checksum: 'c1', visibility: AssetVisibility.locked);
      expect(await missingIds(includeArchived: true), isEmpty);
    });

    test('external libraries (their checksum hashes the path)', () async {
      await remote(checksum: 'c1', libraryId: 'lib-1');
      expect(await missingIds(), isEmpty);
    });

    test("a partner's asset (or another user's in a shared album)", () async {
      final theirs = await remote(ownerId: partner, checksum: 'c1');
      final album = await ctx.newRemoteAlbum(ownerId: partner);
      await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: theirs.id);

      expect(await missingIds(), isEmpty);
    });
  });

  group('getMissing: fields, order and albums', () {
    test('newest first, with size from EXIF and the taken date', () async {
      final older = await remote(checksum: 'c1', createdAt: DateTime.utc(2024, 1, 1));
      final newer = await remote(checksum: 'c2', createdAt: DateTime.utc(2025, 6, 1), name: 'IMG_0002.JPG');
      await ctx.db
          .into(ctx.db.remoteExifEntity)
          .insert(RemoteExifEntityCompanion(assetId: Value(newer.id), fileSize: const Value(123456)));

      final missing = await sut.getMissing(me);
      expect(missing.map((a) => a.id), [newer.id, older.id]);
      expect(missing.first.name, 'IMG_0002.JPG');
      expect(missing.first.checksum, 'c2');
      expect(missing.first.fileSize, 123456);
      expect(missing.first.createdAt, DateTime.utc(2025, 6, 1));
      expect(missing.last.fileSize, isNull);
    });

    test('in no album: firstAlbum is null (saved to DCIM itself)', () async {
      await remote(checksum: 'c1');
      final missing = await sut.getMissing(me);
      expect(missing.single.albums, isEmpty);
      expect(missing.single.firstAlbum, isNull);
    });

    test('in several albums: all listed oldest first, the oldest is the one it is saved in', () async {
      final a = await remote(checksum: 'c1');
      final trip = await ctx.newRemoteAlbum(ownerId: me, name: 'Trip', createdAt: DateTime.utc(2025));
      final family = await ctx.newRemoteAlbum(ownerId: me, name: 'Family', createdAt: DateTime.utc(2023));
      final shared = await ctx.newRemoteAlbum(ownerId: partner, name: 'Shared', createdAt: DateTime.utc(2024));
      for (final album in [trip, family, shared]) {
        await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: a.id);
      }

      final missing = (await sut.getMissing(me)).single;
      expect(missing.albums.map((x) => x.name), ['Family', 'Shared', 'Trip']);
      expect(missing.firstAlbum, MissingAssetAlbum(id: family.id, name: 'Family'));
    });

    test('albums of assets that are not missing are not read into the result', () async {
      final present = await remote(checksum: 'c1');
      final absent = await remote(checksum: 'c2');
      await ctx.newLocalAsset(checksum: 'c1');
      final album = await ctx.newRemoteAlbum(ownerId: me, name: 'Trip');
      await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: present.id);
      await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: absent.id);

      final missing = await sut.getMissing(me);
      expect(missing.single.id, absent.id);
      expect(missing.single.firstAlbum?.name, 'Trip');
    });
  });

  group('§6: a downloaded copy is never uploaded again (backup.repository unchanged)', () {
    late BackupRepository backup;

    setUp(() {
      backup = BackupRepository(ctx.db);
    });

    test('a downloaded original in a backup-selected DCIM album is no backup candidate', () async {
      final server = await remote(checksum: 'c1');
      expect(await missingIds(), [server.id]);

      // The download: the phone's gallery gains the file in DCIM/Trip, and hashing gives it the server's
      // checksum. The user even selects that album for backup.
      final album = await ctx.newLocalAlbum(name: 'Trip', backupSelection: BackupSelection.selected);
      final copy = await ctx.newLocalAsset(checksum: 'c1', name: server.name);
      await ctx.newLocalAlbumAsset(albumId: album.id, assetId: copy.id);

      expect(await backup.getCandidates(me), isEmpty);
      expect((await backup.getAllCounts(me)).remainder, 0);
      expect(await missingIds(), isEmpty);
    });

    test("why own assets only: a partner's photo saved on the phone would be uploaded as the user's own", () async {
      await remote(ownerId: partner, checksum: 'p1');
      final album = await ctx.newLocalAlbum(backupSelection: BackupSelection.selected);
      final copy = await ctx.newLocalAsset(checksum: 'p1');
      await ctx.newLocalAlbumAsset(albumId: album.id, assetId: copy.id);

      expect((await backup.getCandidates(me)).map((a) => a.id), [copy.id]);
      expect(await missingIds(), isEmpty, reason: "the partner's photo is never offered for download");
    });
  });
}
