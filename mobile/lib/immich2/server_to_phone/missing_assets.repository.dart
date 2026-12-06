// Immich²: Server → phone. "On the server, not on the phone": by checksum, never by name
// (docs/design/two-way-sync.md §3, SPECIFICATION.md §3.3). Reads the drift tables only, no network.
//
// Written with drift's Dart query builder, not a .drift file: upstream's build.yaml generates drift code only under
// data/db/ and infrastructure/repositories/, and this keeps upstream's files untouched.
import 'package:drift/drift.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.drift.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';

final immich2MissingAssetsRepositoryProvider = Provider<Immich2MissingAssetsRepository>(
  (ref) => Immich2MissingAssetsRepository(ref.watch(driftProvider)),
);

class Immich2MissingAssetsRepository {
  final Drift _db;

  const Immich2MissingAssetsRepository(this._db);

  /// The user's own server assets whose checksum matches no local asset, newest first.
  ///
  /// Left out: the server's trash, hidden (live-photo motion parts) and locked assets, external libraries (their
  /// checksum hashes the path, not the content), other users' assets (partners, shared albums), and archived ones
  /// unless [includeArchived].
  Future<List<MissingAsset>> getMissing(String userId, {bool includeArchived = false}) async {
    final rae = _db.remoteAssetEntity;
    final exif = _db.remoteExifEntity;
    final where = _missingFilter(rae, userId, includeArchived);

    final assetQuery = _db.select(rae).join([leftOuterJoin(exif, exif.assetId.equalsExp(rae.id))])
      ..where(where)
      ..orderBy([OrderingTerm.desc(rae.createdAt), OrderingTerm.asc(rae.id)]);
    final assetRows = await assetQuery.get();
    if (assetRows.isEmpty) {
      return const [];
    }

    final albums = await _albumsOfMissing(userId, includeArchived);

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

  Expression<bool> _missingFilter($RemoteAssetEntityTable rae, String userId, bool includeArchived) {
    final lae = _db.localAssetEntity;
    final visibilities = [AssetVisibility.timeline, if (includeArchived) AssetVisibility.archive];
    return rae.ownerId.equals(userId) &
        rae.deletedAt.isNull() &
        rae.visibility.isInValues(visibilities) &
        rae.libraryId.isNull() &
        notExistsQuery(
          _db.selectOnly(lae)
            ..addColumns([lae.id])
            ..where(lae.checksum.equalsExp(rae.checksum)),
        );
  }

  /// Album links of the missing assets: asset id → its albums, oldest first (createdAt, then id).
  Future<Map<String, List<MissingAssetAlbum>>> _albumsOfMissing(String userId, bool includeArchived) async {
    final rae = _db.remoteAssetEntity;
    final link = _db.remoteAlbumAssetEntity;
    final album = _db.remoteAlbumEntity;

    final missingIds = _db.selectOnly(rae)
      ..addColumns([rae.id])
      ..where(_missingFilter(rae, userId, includeArchived));

    final query = _db.select(link).join([innerJoin(album, album.id.equalsExp(link.albumId))])
      ..where(link.assetId.isInQuery(missingIds))
      ..orderBy([OrderingTerm.asc(album.createdAt), OrderingTerm.asc(album.id)]);

    final result = <String, List<MissingAssetAlbum>>{};
    for (final row in await query.get()) {
      final a = row.readTable(album);
      (result[row.readTable(link).assetId] ??= []).add(MissingAssetAlbum(id: a.id, name: a.name));
    }
    return result;
  }
}
