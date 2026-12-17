import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_batch.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_plan.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_sync.provider.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';

void main() {
  MissingAsset asset(int i, {bool live = false}) => MissingAsset(
    id: '$i',
    checksum: '$i',
    name: '$i.jpg',
    type: AssetType.image,
    createdAt: DateTime.utc(2026),
    livePhotoVideoId: live ? 'motion' : null,
  );
  test('offline album change preserves the picker but drops previous counts and missing files', () {
    const albums = [ServerAlbum(id: 'a', name: 'A', count: 1), ServerAlbum(id: 'b', name: 'B', count: 3)];
    final old = const AlbumSyncState(selected: {'a'}).progress(
      busy: false,
      plan: AlbumPlan(albums: albums, total: 1, missing: [asset(1)]),
    );
    expect(old.withChoice({'a'}, true, busy: true).plan?.missing, hasLength(1));
    final failed = old
        .withChoice({'b'}, true, busy: false)
        .withChoice({'b'}, true, busy: true)
        .progress(busy: false, error: 'offline');
    expect(failed.selected, {'b'});
    expect(failed.albums, albums);
    expect(failed.plan, isNull);
  });
  test('twelve failures cannot starve the next eligible item or restore an archived thirteenth', () {
    final pass = AlbumPass();
    final pending = List.generate(14, (i) => asset(i));
    expect(pass.next(pending, wifiPhotos: false, wifiVideos: false), hasLength(12));
    pending.removeAt(12);
    expect(pass.next(pending, wifiPhotos: false, wifiVideos: false).single.id, '13');
    expect(pass.next(pending, wifiPhotos: false, wifiVideos: false), isEmpty);
  });
  test('a live pair waits when either part needs Wi-Fi', () {
    final pass = AlbumPass();
    final live = [asset(0, live: true)];
    expect(pass.next(live, wifiPhotos: true, wifiVideos: false), isEmpty);
    expect(pass.next(live, wifiPhotos: false, wifiVideos: true), isEmpty);
    expect(pass.next(live, wifiPhotos: false, wifiVideos: false), hasLength(1));
  });
  test('changing selection abandons a pending batch and stops scheduling the old scope', () async {
    final pass = AlbumPass();
    final pending = pass.waitFor(Completer<int>().future);
    pass.stop();
    expect(await pending, isNull);
    expect(pass.next([asset(1)], wifiPhotos: false, wifiVideos: false), isEmpty);
    expect(AlbumPass().next([asset(2)], wifiPhotos: false, wifiVideos: false).single.id, '2');
  });
  test('missing terminal callback releases the controller at its deadline', () async {
    expect(await AlbumPass().waitFor(Completer<int>().future, limit: Duration.zero), isNull);
  });
}
