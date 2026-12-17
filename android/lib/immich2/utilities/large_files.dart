import 'package:drift/drift.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';

typedef LargeFile = ({RemoteAsset asset, int bytes});

/// Apply ownership before the upstream 250-item limit. A partner's library may be larger.
Future<List<LargeFile>> largestOriginals(Drift db, String owner) {
  final asset = db.remoteAssetEntity;
  final exif = db.remoteExifEntity;
  final query = db.select(asset).join([innerJoin(exif, exif.assetId.equalsExp(asset.id))])
    ..where(
      asset.ownerId.equals(owner) &
          asset.deletedAt.isNull() &
          asset.visibility.equalsValue(AssetVisibility.timeline) &
          exif.fileSize.isBiggerThanValue(0),
    )
    ..orderBy([OrderingTerm.desc(exif.fileSize), OrderingTerm.asc(asset.id)])
    ..limit(250);
  return query.map((row) => (asset: row.readTable(asset).toDto(), bytes: row.read(exif.fileSize)!)).get();
}
