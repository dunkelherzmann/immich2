import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/data/db/main/table/remote/exif.drift.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart' as domain;
import 'package:immich_mobile/immich2/utilities/large_files.dart';
import 'package:immich_mobile/immich2/utilities/server_assets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/api.dart';

import '../repository_context.dart';

class _Asset extends Mock implements AssetResponseDto {}

void main() {
  test('large file visibility request omits legacy and empty filters', () {
    expect(jsonDecode(jsonEncode(largeFileQuery(['a', 'b']))), {
      'size': 250,
      'filter': {
        'visibility': {'eq': 'timeline'},
        'or': [
          for (final id in ['a', 'b'])
            {
              'id': {'eq': id},
            },
        ],
      },
    });
  });
  test('partner videos cannot displace the largest owned originals', () async {
    final ctx = MediumRepositoryContext();
    addTearDown(ctx.dispose);
    final owner = (await ctx.newUser()).id;
    final partner = (await ctx.newUser()).id;
    Future<void> add(
      String user,
      int bytes, {
      domain.AssetVisibility visibility = domain.AssetVisibility.timeline,
    }) async {
      final item = await ctx.newRemoteAsset(ownerId: user, visibility: visibility, type: domain.AssetType.video);
      await ctx.db
          .into(ctx.db.remoteExifEntity)
          .insert(RemoteExifEntityCompanion(assetId: Value(item.id), fileSize: Value(bytes)));
    }

    await ctx.db.transaction(() async {
      for (var i = 0; i < 250; i++) {
        await add(partner, i + 100);
      }
      await add(owner, 5);
      await add(owner, 1000, visibility: domain.AssetVisibility.locked);
      await add(owner, 30);
    });
    final result = await largestOriginals(ctx.db, owner);
    expect(result.map((row) => row.bytes), [30, 5]);
    expect(result.every((row) => row.asset.ownerId == owner), isTrue);
    final locked = _Asset();
    when(() => locked.id).thenReturn(result.first.asset.id);
    when(() => locked.ownerId).thenReturn(owner);
    when(() => locked.visibility).thenReturn(AssetVisibility.locked);
    when(() => locked.isTrashed).thenReturn(false);
    // One stale timeline row is now locked and the other no longer exists.
    expect(visibleOriginals(result, [locked], owner), isEmpty);
  });

  test('only owned timeline assets can enter the utilities list', () {
    final asset = _Asset();
    when(() => asset.ownerId).thenReturn('owner');
    when(() => asset.isTrashed).thenReturn(false);
    for (final visibility in AssetVisibility.values) {
      when(() => asset.visibility).thenReturn(visibility);
      expect(eligibleUtilityAsset(asset, 'owner'), visibility == AssetVisibility.timeline);
      expect(eligibleUtilityAsset(asset, 'partner'), isFalse);
    }
    when(() => asset.visibility).thenReturn(AssetVisibility.timeline);
    when(() => asset.isTrashed).thenReturn(true);
    expect(eligibleUtilityAsset(asset, 'owner'), isFalse);
  });

  test('coordinates require both fields and allow the equator and prime meridian', () {
    final asset = _Asset();
    when(() => asset.exifInfo).thenReturn(const Optional.absent());
    expect(assetPoint(asset), isNull);
    final exif = ExifResponseDto(latitude: const Optional.present(0));
    when(() => asset.exifInfo).thenReturn(Optional.present(exif));
    expect(assetPoint(asset), isNull);
    exif.longitude = const Optional.present(0);
    expect(assetPoint(asset)?.latitude, 0);
    expect(assetPoint(asset)?.longitude, 0);
  });
}
