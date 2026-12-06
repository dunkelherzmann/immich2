// Immich²: Server → phone on a real phone (emulator) against the local Immich test server (docs/design/two-way-sync.md
// §7): check → download everything listed → the files are in DCIM/Immich2[/<album>] with their taken dates and the
// server's fingerprints → a second check lists nothing → a backup run, even with those albums selected, uploads nothing
// → a photo force-deleted on the server is gone from the next check.
//
// Test account and test media only. Run by scripts/immich2-device-test.sh, which passes the account with
// --dart-define and checks the gallery from outside afterwards.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' show MultipartFile;
import 'package:immich_mobile/data/db/main/table/local/album.drift.dart';
import 'package:immich_mobile/data/store.dart';
import 'package:immich_mobile/domain/models/album/local_album.model.dart';
import 'package:immich_mobile/immich2/server_to_phone/download.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/hash_all.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_assets.repository.dart';
import 'package:immich_mobile/main.dart' as app;
import 'package:immich_mobile/providers/asset_viewer/download.provider.dart';
import 'package:immich_mobile/providers/auth.provider.dart';
import 'package:immich_mobile/providers/background_sync.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/providers/websocket.provider.dart';
import 'package:immich_mobile/services/api.service.dart';
import 'package:immich_mobile/services/foreground_upload.service.dart';
import 'package:immich_mobile/utils/bootstrap.dart';
import 'package:immich_mobile/wm_executor.dart';
import 'package:integration_test/integration_test.dart';
import 'package:openapi/api.dart';

const _url = String.fromEnvironment('IMMICH2_TEST_URL');
const _email = String.fromEnvironment('IMMICH2_TEST_EMAIL');
const _password = String.fromEnvironment('IMMICH2_TEST_PASSWORD');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('check, download, check again, backup uploads nothing', (tester) async {
    expect(_url, isNotEmpty, reason: 'pass the test account with --dart-define');
    // initApp() replaces FlutterError.onError; a failed expect then hangs the run instead of ending it. Put it back.
    final testOnError = FlutterError.onError;
    await app.initApp();
    FlutterError.onError = testOnError;
    await workerManagerPatch.init(dynamicSpawning: true, isolatesCount: max(Platform.numberOfProcessors - 1, 5));
    final (dataController, apiService) = await Bootstrap.initDomain();
    final container = ProviderContainer(
      overrides: Store.overrideWith(dataController: dataController, apiService: apiService),
    );
    final db = container.read(driftProvider);

    await apiService.resolveAndSetEndpoint(_url);
    await container.read(authProvider.notifier).login(_email, _password);
    final user = container.read(currentUserProvider);
    expect(user, isNotNull, reason: 'logged in to the test server');

    // The server side, for comparing afterwards.
    final serverAssets = await _serverAssets(apiService);
    // ignore: avoid_print
    print('IMMICH2: server has ${serverAssets.length} assets');

    final sync = container.read(backgroundSyncProvider);
    final missingRepo = container.read(immich2MissingAssetsRepositoryProvider);
    final hashAll = container.read(immich2HashAllServiceProvider);

    Future<void> scan() async {
      expect(await sync.syncRemote(), isTrue, reason: 'remote sync');
      await sync.syncLocal(full: true);
      final last = await hashAll.hashAll().last;
      expect(last.isDone, isTrue);
    }

    // 1. Check.
    await scan();
    final missing = await missingRepo.getMissing(user!.id);
    // ignore: avoid_print
    print('IMMICH2: missing ${missing.map((m) => '${m.name}→${m.firstAlbum?.name}').toList()}');
    expect(missing.map((m) => m.id).toSet(), serverAssets.keys.toSet(), reason: 'the phone starts with none of them');
    expect(await missingRepo.countUnhashedLocal(), 0);

    // 2. Download everything listed, with upstream's download page listening.
    final pageState = container.read(downloadStateProvider.notifier);
    final seenOnPage = <String>{};
    final pageSub = pageState.stream.listen((state) => seenOnPage.addAll(state.taskProgress.keys));
    final result = await container
        .read(immich2DownloadServiceProvider)
        .download(missing)
        .timeout(const Duration(minutes: 5));
    await pageSub.cancel();
    // ignore: avoid_print
    print('IMMICH2: result $result; on the download page: $seenOnPage');
    expect(result.statuses.values.toSet(), {Immich2DownloadStatus.saved});
    expect(result.count, missing.length);
    expect(seenOnPage, isNotEmpty, reason: "progress shows on upstream's download page");
    expect(seenOnPage.every((id) => id.startsWith('immich2_')), isTrue);

    // 3. The copies are local assets now, with the server's fingerprints and taken dates.
    final local = await db.select(db.localAssetEntity).get();
    for (final asset in missing) {
      final copy = local.where((l) => l.checksum == asset.checksum).toList();
      expect(copy, hasLength(1), reason: '${asset.name} saved once, with the server checksum');
      expect(
        copy.single.createdAt.toUtc(),
        asset.createdAt.toUtc(),
        reason: '${asset.name} keeps its taken date',
      );
    }

    // 4. A second check lists nothing.
    await scan();
    expect(await missingRepo.getMissing(user.id), isEmpty, reason: 'second check lists nothing');

    // 5. Backup, even with the DCIM/Immich2 albums the copies are in selected, uploads nothing.
    final copyIds = local.where((l) => missing.any((m) => m.checksum == l.checksum)).map((l) => l.id).toSet();
    final links = await db.select(db.localAlbumAssetEntity).get();
    final copyAlbumIds = links.where((l) => copyIds.contains(l.assetId)).map((l) => l.albumId).toSet();
    final albums = await db.select(db.localAlbumEntity).get();
    // ignore: avoid_print
    print('IMMICH2: albums of the copies ${albums.where((a) => copyAlbumIds.contains(a.id)).map((a) => a.name).toList()}');
    for (final albumId in copyAlbumIds) {
      await (db.update(db.localAlbumEntity)..where((a) => a.id.equals(albumId))).write(
        const LocalAlbumEntityCompanion(backupSelection: Value(BackupSelection.selected)),
      );
    }
    final upload = container.read(foregroundUploadServiceProvider);
    expect(await upload.getBackupCandidates(user.id), isEmpty, reason: 'no backup candidates');
    await upload.uploadCandidates(user.id, Completer<void>());
    expect((await _serverAssets(apiService)).length, serverAssets.length, reason: 'backup uploaded nothing');

    // 6. A photo deleted on the server (force delete, not the trash) drops out of the next check (bugs.md, line 11).
    // A new photo, made unique by a few extra bytes after an existing one, so the test server ends as it started.
    container.read(websocketProvider.notifier).connect();
    final original = await apiService.assetsApi.downloadAssetWithHttpInfo(serverAssets.keys.first);
    final bytes = [...original.bodyBytes, ...List.generate(16, (_) => Random().nextInt(256))];
    final now = DateTime.now();
    final uploaded = await apiService.assetsApi.uploadAsset(
      MultipartFile.fromBytes('assetData', bytes, filename: 'immich2-deleted.jpg'),
      now,
      now,
    );
    final deletedId = uploaded!.id;
    await scan();
    expect(
      (await missingRepo.getMissing(user.id)).map((m) => m.id),
      contains(deletedId),
      reason: 'the new server photo is listed',
    );
    await apiService.assetsApi.deleteAssets(AssetBulkDeleteDto(ids: [deletedId], force: const Optional.present(true)));
    await Future.delayed(const Duration(seconds: 3));
    await scan();
    expect(
      (await missingRepo.getMissing(user.id)).map((m) => m.id),
      isNot(contains(deletedId)),
      reason: 'the photo deleted on the server is no longer listed',
    );
    // ignore: avoid_print
    print('IMMICH2: PASS');
  }, timeout: const Timeout(Duration(minutes: 10)));
}

Future<Map<String, AssetResponseDto>> _serverAssets(ApiService api) async {
  final page = await api.searchApi.searchAssets(MetadataSearchDto(size: const Optional.present(1000)));
  return {for (final asset in page!.assets.items) asset.id: asset};
}
