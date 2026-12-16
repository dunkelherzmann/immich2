// Immich²: Server → phone. "On the server, not on the phone": by checksum, never by name
// (docs/design/two-way-sync.md §3, SPECIFICATION.md §3.3). Reads the drift tables only, no network.
//
// Written with drift's Dart query builder, not a .drift file: upstream's build.yaml generates drift code only under
// data/db/ and infrastructure/repositories/, and this keeps upstream's files untouched.
import 'package:drift/drift.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.drift.dart';
import 'package:immich_mobile/domain/models/album/album.model.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_plan.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';

final immich2MissingAssetsRepositoryProvider = Provider<Immich2MissingAssetsRepository>(
  (ref) => Immich2MissingAssetsRepository(ref.watch(driftProvider)),
);

class Immich2MissingAssetsRepository {
  final Drift _db;

  const Immich2MissingAssetsRepository(this._db);

  /// Keep empty owned albums selectable so their first addition is picked up on the next pass.
  Future<AlbumPlan> getAlbumPlan(String userId, Set<String> selected) => _db.transaction(() async {
    final album = _db.remoteAlbumEntity;
    final member = _db.remoteAlbumUserEntity;
    final link = _db.remoteAlbumAssetEntity;
    final asset = _db.remoteAssetEntity;
    final count = asset.checksum.count(distinct: true);
    final query = _db.selectOnly(album)
      ..addColumns([album.id, album.name, count])
      ..join([
        innerJoin(member, member.albumId.equalsExp(album.id)),
        leftOuterJoin(link, link.albumId.equalsExp(album.id)),
        leftOuterJoin(asset, asset.id.equalsExp(link.assetId) & _eligible(asset, userId, false)),
      ])
      ..where(member.userId.equals(userId) & member.role.equalsValue(AlbumUserRole.owner))
      ..groupBy([album.id])
      ..orderBy([OrderingTerm.asc(album.name.lower()), OrderingTerm.asc(album.id)]);
    final albums = await query
        .map((row) => ServerAlbum(id: row.read(album.id)!, name: row.read(album.name)!, count: row.read(count)!))
        .get();
    final ids = albums.map((a) => a.id).where(selected.contains).toSet();
    if (ids.isEmpty) {
      return AlbumPlan(albums: albums, missing: const [], total: 0);
    }

    final included = _db.selectOnly(link)
      ..addColumns([link.assetId])
      ..where(link.albumId.isIn(ids));
    final eligible = _eligible(asset, userId, false) & asset.id.isInQuery(included);
    final totals = _db.selectOnly(asset)
      ..addColumns([count])
      ..where(eligible);
    final total = (await totals.getSingle()).read(count)!;
    final where = _missingFilter(asset, userId, false) & asset.id.isInQuery(included);
    final missing = await _getMissing(where, selected: ids);
    return AlbumPlan(albums: albums, missing: missing, total: total);
  });

  /// The user's own server assets missing an original or its separate motion video, newest first.
  ///
  /// Left out: the server's trash, hidden (live-photo motion parts) and locked assets, external libraries (their
  /// checksum hashes the path, not the content), other users' assets (partners, shared albums), and archived ones
  /// unless [includeArchived].
  Future<List<MissingAsset>> getMissing(String userId, {bool includeArchived = false}) =>
      _getMissing(_missingFilter(_db.remoteAssetEntity, userId, includeArchived));

  Future<List<MissingAsset>> _getMissing(Expression<bool> where, {Set<String>? selected}) async {
    final rae = _db.remoteAssetEntity;
    final exif = _db.remoteExifEntity;

    final needsMotion = _needsMotion(rae);
    final local = _db.localAssetEntity;
    final onPhone = existsQuery(
      _db.selectOnly(local)
        ..addColumns([local.id])
        ..where(local.checksum.equalsExp(rae.checksum)),
    );
    final assetQuery = _db.select(rae).join([leftOuterJoin(exif, exif.assetId.equalsExp(rae.id))])
      ..addColumns([needsMotion, onPhone])
      ..where(where)
      ..orderBy([OrderingTerm.desc(rae.createdAt), OrderingTerm.asc(rae.id)]);
    final assetRows = await assetQuery.get();
    if (assetRows.isEmpty) {
      return const [];
    }

    final albums = await _albumsOfMissing(where, selected);

    return assetRows.map((row) {
      final asset = row.readTable(rae);
      return MissingAsset(
        id: asset.id,
        checksum: asset.checksum,
        name: asset.name,
        type: asset.type,
        createdAt: asset.createdAt,
        localDateTime: asset.localDateTime,
        fileSize: row.read(exif.fileSize),
        durationMs: asset.durationMs,
        isEdited: asset.isEdited,
        livePhotoVideoId: asset.livePhotoVideoId,
        needsMotion: row.read(needsMotion),
        originalOnPhone: row.read(onPhone)!,
        stackId: asset.stackId,
        albums: albums[asset.id] ?? const [],
      );
    }).toList();
  }

  /// Local assets still without a checksum (hashing not finished, or files the phone can't read).
  Future<int> countUnhashedLocal() async {
    final lae = _db.localAssetEntity;
    final count = lae.id.count();
    final query = _db.selectOnly(lae)
      ..addColumns([count])
      ..where(lae.checksum.isNull());
    return (await query.map((row) => row.read(count)).getSingle()) ?? 0;
  }

  Expression<bool> _eligible($RemoteAssetEntityTable rae, String userId, bool includeArchived) {
    final visibilities = [AssetVisibility.timeline, if (includeArchived) AssetVisibility.archive];
    return rae.ownerId.equals(userId) &
        rae.deletedAt.isNull() &
        rae.visibility.isInValues(visibilities) &
        rae.libraryId.isNull();
  }

  Expression<bool> _missingFilter($RemoteAssetEntityTable asset, String userId, bool includeArchived) {
    final local = _db.localAssetEntity;
    final needsOriginal = notExistsQuery(
      _db.selectOnly(local)
        ..addColumns([local.id])
        ..where(local.checksum.equalsExp(asset.checksum)),
    );
    return _eligible(asset, userId, includeArchived) & (needsOriginal | _needsMotion(asset));
  }

  Expression<bool> _needsMotion($RemoteAssetEntityTable asset) {
    final local = _db.localAssetEntity;
    final motion = _db.alias(asset, 'motion');
    // A previous attempt may have saved only the still. Retry just the absent part.
    return asset.type.equalsValue(AssetType.image) &
        // SQL LIKE folds case. Match the downloader's literal .MP marker.
        FunctionCallExpression<int>('instr', [asset.name, const Constant('.MP')]).equals(0) &
        existsQuery(
          _db.selectOnly(motion)
            ..addColumns([motion.id])
            ..where(
              motion.id.equalsExp(asset.livePhotoVideoId) &
                  motion.ownerId.equalsExp(asset.ownerId) &
                  motion.deletedAt.isNull() &
                  motion.libraryId.isNull() &
                  motion.visibility.equalsValue(AssetVisibility.hidden) &
                  notExistsQuery(
                    _db.selectOnly(local)
                      ..addColumns([local.id])
                      ..where(local.checksum.equalsExp(motion.checksum)),
                  ),
            ),
        );
  }

  /// Album links of the missing assets: asset id → its albums, oldest first (createdAt, then id).
  Future<Map<String, List<MissingAssetAlbum>>> _albumsOfMissing(Expression<bool> where, Set<String>? selected) async {
    final rae = _db.remoteAssetEntity;
    final link = _db.remoteAlbumAssetEntity;
    final album = _db.remoteAlbumEntity;

    final missingIds = _db.selectOnly(rae)
      ..addColumns([rae.id])
      ..where(where);

    final query = _db.select(link).join([innerJoin(album, album.id.equalsExp(link.albumId))])
      ..where(link.assetId.isInQuery(missingIds))
      ..orderBy([OrderingTerm.asc(album.createdAt), OrderingTerm.asc(album.id)]);

    if (selected != null) {
      query.where(link.albumId.isIn(selected));
    }
    final result = <String, List<MissingAssetAlbum>>{};
    for (final row in await query.get()) {
      final a = row.readTable(album);
      (result[row.readTable(link).assetId] ??= []).add(MissingAssetAlbum(id: a.id, name: a.name));
    }
    return result;
  }
}
