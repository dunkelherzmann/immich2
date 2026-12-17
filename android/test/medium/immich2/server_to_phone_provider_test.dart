// Immich²: Server → phone, the page's state (SPECIFICATION.md §3.2, §3.3, §3.7) against a drift test database, with
// the server sync, the gallery permission and the native hasher faked.
// ignore_for_file: close_sinks
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/enums.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.drift.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/config/app_config.dart';
import 'package:immich_mobile/domain/models/user.model.dart';
import 'package:immich_mobile/domain/services/device_permission.service.dart';
import 'package:immich_mobile/domain/services/user.service.dart';
import 'package:immich_mobile/domain/utils/background_sync.dart';
import 'package:immich_mobile/immich2/server_to_phone/hash_all.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/server_to_phone.provider.dart';
import 'package:immich_mobile/immich2/server_to_phone/settings.dart';
import 'package:immich_mobile/infrastructure/repositories/settings.repository.dart';
import 'package:immich_mobile/providers/background_sync.provider.dart';
import 'package:immich_mobile/providers/gallery_permission.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/repositories/permission.repository.dart';
import 'package:immich_mobile/utils/option.dart';
import 'package:mocktail/mocktail.dart';

import '../repository_context.dart';

class _MockBackgroundSync extends Mock implements BackgroundSyncManager {}

class _MockUserService extends Mock implements UserService {}

class _MockPermissionRepository extends Mock implements DevicePermissionRepository {}

class _FakeGalleryPermission extends GalleryPermissionNotifier {
  DevicePermissionStatus status;
  DevicePermissionStatus afterRequest;
  int requests = 0;

  _FakeGalleryPermission(this.status, {DevicePermissionStatus? afterRequest})
    : afterRequest = afterRequest ?? status,
      super(DevicePermissionService(_MockPermissionRepository()));

  @override
  Future<DevicePermissionStatus> getGalleryPermissionStatus() async => state = status;

  @override
  Future<DevicePermissionStatus> requestGalleryPermission() async {
    requests++;
    return state = status = afterRequest;
  }
}

class _FakeHashAll implements Immich2HashAllService {
  StreamController<HashAllProgress>? controller;
  bool cancelled = false;
  final started = Completer<void>();

  @override
  Stream<HashAllProgress> hashAll() {
    final c = controller = StreamController<HashAllProgress>(onCancel: () => cancelled = true);
    if (!started.isCompleted) {
      started.complete();
    }
    return c.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MediumRepositoryContext ctx;
  late _MockBackgroundSync sync;
  late _FakeHashAll hashAll;
  late _FakeGalleryPermission permission;
  late ProviderContainer container;
  late String me;

  ProviderContainer makeContainer() {
    final users = _MockUserService();
    when(
      () => users.tryGetMyUser(),
    ).thenReturn(UserDto(id: me, email: 'me@test', name: 'me', profileChangedAt: DateTime(2026)));
    when(() => users.watchMyUser()).thenAnswer((_) => const Stream.empty());
    return ProviderContainer(
      overrides: [
        driftProvider.overrideWithValue(ctx.db),
        backgroundSyncProvider.overrideWithValue(sync),
        immich2HashAllServiceProvider.overrideWithValue(hashAll),
        // A fresh notifier per container (a disposed container disposes it), with the status the test set.
        galleryPermissionNotifier.overrideWith(
          (_) => permission = _FakeGalleryPermission(permission.status, afterRequest: permission.afterRequest),
        ),
        currentUserProvider.overrideWith((_) => CurrentUserProvider(users)),
      ],
    );
  }

  /// Keeps the auto-disposed state alive, as the open page does, and waits for the remembered values.
  Future<ServerToPhoneNotifier> open() async {
    container.listen(immich2ServerToPhoneProvider, (_, _) {});
    for (var i = 0; i < 50 && !container.read(immich2ServerToPhoneProvider).loaded; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return container.read(immich2ServerToPhoneProvider.notifier);
  }

  ServerToPhoneState read() => container.read(immich2ServerToPhoneProvider);

  /// One of my server assets, in no external library (the context's default is a random library).
  Future<RemoteAssetEntityData> own({
    required String checksum,
    DateTime? createdAt,
    AssetVisibility? visibility,
  }) async {
    final asset = await ctx.newRemoteAsset(
      ownerId: me,
      checksum: checksum,
      createdAt: createdAt,
      visibility: visibility,
    );
    await (ctx.db.update(
      ctx.db.remoteAssetEntity,
    )..where((t) => t.id.equals(asset.id))).write(const RemoteAssetEntityCompanion(libraryId: Value(null)));
    return asset;
  }

  setUp(() async {
    ctx = MediumRepositoryContext();
    me = (await ctx.newUser()).id;
    sync = _MockBackgroundSync();
    when(() => sync.syncRemote()).thenAnswer((_) async => true);
    when(() => sync.syncLocal()).thenAnswer((_) async {});
    hashAll = _FakeHashAll();
    permission = _FakeGalleryPermission(DevicePermissionStatus.granted);
    container = makeContainer();
  });

  tearDown(() async {
    container.dispose();
    await ctx.dispose();
  });

  /// Runs a scan whose fingerprinting finishes at once with [failed] unreadable files.
  Future<ScanOutcome> scanAndFinish(ServerToPhoneNotifier notifier, {int failed = 0}) async {
    final outcome = notifier.scan();
    await hashAll.started.future;
    hashAll.controller!
      ..add(const HashAllProgress(total: 0, processed: 0, failed: 0))
      ..add(HashAllProgress(total: 3, processed: 3, failed: failed));
    await hashAll.controller!.close();
    return outcome;
  }

  test('a scan lists the server photos whose fingerprint is on no phone photo, newest first', () async {
    final notifier = await open();
    await ctx.newLocalAsset(checksum: 'here');
    await own(checksum: 'here');
    final older = await own(checksum: 'a', createdAt: DateTime(2020));
    final newer = await own(checksum: 'b', createdAt: DateTime(2024));

    expect(await scanAndFinish(notifier), ScanOutcome.done);

    expect(read().missing!.map((a) => a.id), [newer.id, older.id]);
    expect(read().remote.map((a) => a.id), [newer.id, older.id]);
    expect(read().isScanning, isFalse);
    expect(read().lastScanFailed, isFalse);
    verify(() => sync.syncRemote()).called(1);
    verify(() => sync.syncLocal()).called(1);
  });

  test('an unreachable server leaves the last result and asks for Retry', () async {
    final notifier = await open();
    final asset = await own(checksum: 'a');
    await scanAndFinish(notifier);

    when(() => sync.syncRemote()).thenAnswer((_) async => false);
    expect(await notifier.scan(), ScanOutcome.serverUnreachable);

    expect(read().lastScanFailed, isTrue);
    expect(read().isScanning, isFalse);
    expect(read().missing!.map((a) => a.id), [asset.id]);
    // Kept, but not shown while the scan failed (mockup frame 14): it shows again once a scan works.
    expect(read().showsResult, isFalse);

    when(() => sync.syncRemote()).thenAnswer((_) async => true);
    final firstRun = hashAll.controller;
    final outcome = notifier.scan();
    for (var i = 0; i < 50 && identical(hashAll.controller, firstRun); i++) {
      await Future<void>.delayed(Duration.zero);
    }
    hashAll.controller!.add(const HashAllProgress(total: 3, processed: 3, failed: 0));
    await hashAll.controller!.close();
    expect(await outcome, ScanOutcome.done);
    expect(read().showsResult, isTrue);
  });

  test('with access to selected photos only nothing starts and Grant permission asks again', () async {
    permission = _FakeGalleryPermission(DevicePermissionStatus.limited, afterRequest: DevicePermissionStatus.granted);
    container.dispose();
    container = makeContainer();
    final notifier = await open();

    expect(await notifier.scan(), ScanOutcome.noFullAccess);
    expect(read().needsFullAccess, isTrue);
    verifyNever(() => sync.syncRemote());

    await notifier.grantPermission();
    expect(read().needsFullAccess, isFalse);
    expect(permission.requests, 1);
  });

  test('with access cut to selected photos since the last scan, the old result is not shown again', () async {
    var notifier = await open();
    await own(checksum: 'a');
    await scanAndFinish(notifier);
    expect(read().missing, hasLength(1));

    permission = _FakeGalleryPermission(DevicePermissionStatus.limited);
    container.dispose();
    container = makeContainer();
    notifier = await open();
    for (var i = 0; i < 50 && !read().needsFullAccess; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    expect(read().needsFullAccess, isTrue);
    expect(read().hasResult, isFalse);
    expect(permission.requests, 0);
  });

  test('unreadable phone photos are reported after the scan', () async {
    final notifier = await open();
    await ctx.newLocalAsset(checksumOption: const Option.none());
    await ctx.newLocalAsset(checksumOption: const Option.none());

    await scanAndFinish(notifier, failed: 2);

    expect(read().unreadable, 2);
    expect(read().unhashed, 0);
  });

  test('unreadable phone photos are still reported as unreadable when the page opens again', () async {
    var notifier = await open();
    await ctx.newLocalAsset(checksumOption: const Option.none());
    await ctx.newLocalAsset(checksumOption: const Option.none());
    await own(checksum: 'a');
    await scanAndFinish(notifier, failed: 2);
    await ctx.newLocalAsset(checksumOption: const Option.none()); // a photo taken since

    container.dispose();
    container = makeContainer();
    notifier = await open();
    for (var i = 0; i < 50 && !read().hasResult; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    expect(read().unreadable, 2);
    expect(read().unhashed, 1);
  });

  test('cancelling while fingerprinting stops the hasher and shows the result with what is left', () async {
    final notifier = await open();
    await ctx.newLocalAsset(checksumOption: const Option.none());
    await ctx.newLocalAsset(checksumOption: const Option.none());
    final asset = await own(checksum: 'a');

    final outcome = notifier.scan();
    await hashAll.started.future;
    hashAll.controller!.add(const HashAllProgress(total: 2, processed: 0, failed: 0));
    await Future<void>.delayed(Duration.zero);
    expect(read().phase, ScanPhase.fingerprinting);

    await notifier.cancel();

    expect(await outcome, ScanOutcome.cancelled);
    expect(hashAll.cancelled, isTrue);
    expect(read().unhashed, 2);
    expect(read().missing!.map((a) => a.id), [asset.id]);
  });

  test('cancelling before fingerprinting changes nothing', () async {
    final notifier = await open();
    final remote = Completer<bool>();
    when(() => sync.syncRemote()).thenAnswer((_) => remote.future);

    final outcome = notifier.scan();
    await Future<void>.delayed(Duration.zero);
    expect(read().phase, ScanPhase.syncing);
    await notifier.cancel();
    remote.complete(true);

    expect(await outcome, ScanOutcome.cancelled);
    expect(read().isScanning, isFalse);
    expect(read().hasResult, isFalse);
    verifyNever(() => sync.syncLocal());
  });

  test('Include archived and the last result are remembered', () async {
    var notifier = await open();
    final archived = await own(checksum: 'a', visibility: AssetVisibility.archive);
    await notifier.setIncludeArchived(true);
    await scanAndFinish(notifier);
    expect(read().missing!.map((a) => a.id), [archived.id]);

    container.dispose();
    container = makeContainer();
    notifier = await open();
    for (var i = 0; i < 50 && !read().hasResult; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    expect(read().includeArchived, isTrue);
    expect(read().scannedAt, isNotNull);
    expect(read().missing!.map((a) => a.id), [archived.id]);
  });

  test('downloaded items leave the list', () async {
    final notifier = await open();
    final a = await own(checksum: 'a');
    final b = await own(checksum: 'b');
    await scanAndFinish(notifier);

    notifier.removeFromList([a.id]);

    expect(read().missing!.map((x) => x.id), [b.id]);
    expect(read().remote.map((x) => x.id), [b.id]);
  });

  test("upstream's settings ignore the immich2 rows", () async {
    final settings = Immich2ServerToPhoneSettings(ctx.db);
    await settings.setIncludeArchived(true);
    await settings.setLastScanAt(DateTime.utc(2026, 12, 6));
    await settings.setLastUnreadable(3);

    final rows = await ctx.db.select(ctx.db.settingsEntity).get();
    expect(
      rows.map((r) => r.key),
      containsAll(['immich2IncludeArchived', 'immich2LastScanAt', 'immich2LastUnreadable']),
    );
    final repository = await SettingsRepository.ensureInitialized(ctx.db);
    expect(repository.appConfig, defaultConfig);
    await SettingsRepository.reset();

    await settings.setIncludeArchived(false);
    expect(await settings.includeArchived(), isFalse);
    expect(await settings.lastScanAt(), DateTime.utc(2026, 12, 6));
    expect(await settings.lastUnreadable(), 3);
  });
}
