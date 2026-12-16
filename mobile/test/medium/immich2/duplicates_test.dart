import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/domain/services/store.service.dart';
import 'package:immich_mobile/immich2/utilities/duplicates.dart';
import 'package:immich_mobile/providers/api.provider.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/api.dart';

import '../../infrastructure/repository.mock.dart';
import '../../service.mocks.dart';
import '../../widget_tester_extensions.dart';

class _Duplicates extends Mock implements DuplicatesApi {}

class _Stack extends Mock implements StackResponseDto {}

class _Stacks extends Mock implements StacksApi {}

class _Assets extends Mock implements AssetsApi {}

class _Server extends Mock implements ServerApi {}

class _Features extends Mock implements ServerFeaturesDto {}

class _Asset extends Mock implements AssetResponseDto {}

AssetResponseDto _asset(String id) {
  final asset = _Asset();
  when(() => asset.id).thenReturn(id);
  when(() => asset.checksum).thenReturn('checksum-$id');
  return asset;
}

void main() {
  final group = DuplicateResponseDto(
    duplicateId: 'group',
    assets: [_asset('a'), _asset('b')],
    suggestedKeepAssetIds: ['b'],
  );
  late _Duplicates duplicates;
  late _Features features;
  late DuplicateReview review;
  setUpAll(() {
    registerFallbackValue(DuplicateResolveDto());
    registerFallbackValue(StackCreateDto());
    registerFallbackValue(AssetBulkUpdateDto());
    registerFallbackValue(AssetBulkDeleteDto());
  });
  setUp(() {
    final api = MockApiService();
    duplicates = _Duplicates();
    final server = _Server();
    features = _Features();
    when(() => api.duplicatesApi).thenReturn(duplicates);
    when(() => api.serverInfoApi).thenReturn(server);
    when(() => server.getServerFeatures()).thenAnswer((_) async => features);
    when(() => features.trash).thenReturn(true);
    when(() => duplicates.getAssetDuplicates()).thenAnswer((_) async => [group]);
    when(
      () => duplicates.resolveDuplicates(any()),
    ).thenAnswer((_) async => [BulkIdResponseDto(id: 'group', success: true)]);
    review = DuplicateReview(api);
  });
  testWidgets('retry preserves the manually chosen keeper when filenames match', (tester) async {
    final store = MockStoreRepository();
    when(
      store.getAll,
    ).thenAnswer((_) async => [const StoreDto(StoreKey.serverEndpoint, 'https://example.invalid/api')]);
    await StoreService.init(storeRepository: store, listenUpdates: false);
    addTearDown(StoreService.I.dispose);
    for (final asset in group.assets) {
      when(() => asset.originalFileName).thenReturn('same.jpg');
      when(() => asset.exifInfo).thenReturn(const Optional.absent());
      when(() => asset.thumbhash).thenReturn(null);
    }
    final assets = _Assets();
    when(() => review.api.assetsApi).thenReturn(assets);
    when(() => assets.deleteAssets(any())).thenThrow(StateError('rejected'));
    tester.view.physicalSize = const Size(500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpConsumerWidget(
      const DuplicatesPage(),
      overrides: [apiServiceProvider.overrideWithValue(review.api)],
    );
    final chips = find.byType(FilterChip);
    List<bool> keep() => tester.widgetList<FilterChip>(chips).map((chip) => chip.selected).toList();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> confirmTrash() async {
      await tap(find.byType(FilledButton));
      await tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    }

    expect(keep(), [false, true]);
    await tap(chips.first);
    await tap(chips.last);
    expect(keep(), [true, false]);
    await confirmTrash();
    verifyNever(() => duplicates.deleteDuplicate(any()));
    when(() => assets.deleteAssets(any())).thenAnswer((_) async {});
    await tap(find.byType(SnackBarAction));
    expect(keep(), [true, false]);
    verify(() => assets.deleteAssets(any())).called(1);
    await confirmTrash();
    final request = verify(() => assets.deleteAssets(captureAny())).captured.single as AssetBulkDeleteDto;
    expect(request.ids, ['b']);
    expect(request.force.value, isFalse);
    verifyNever(() => duplicates.deleteDuplicate(any()));
  });

  test('keep all ignores suggestions and trashes nothing', () async {
    await review.resolve(group, {});
    final request = verify(() => duplicates.resolveDuplicates(captureAny())).captured.single as DuplicateResolveDto;
    expect(request.groups.single.keepAssetIds, ['a', 'b']);
    expect(request.groups.single.trashAssetIds, isEmpty);
  });
  test('trashing a shared crop never merges its albums or metadata into a private keeper', () async {
    final assets = _Assets();
    when(() => review.api.assetsApi).thenReturn(assets);
    when(() => assets.deleteAssets(any())).thenAnswer((_) async {});
    await review.resolve(group, {'b'});
    final request = verify(() => assets.deleteAssets(captureAny())).captured.single as AssetBulkDeleteDto;
    expect(request.ids, ['b']);
    expect(request.force.value, isFalse);
    verifyNever(() => duplicates.deleteDuplicate(any()));
    verifyNever(() => duplicates.resolveDuplicates(any()));
    verifyNever(() => assets.updateAssets(any()));
  });
  test('a new match during a manual move stays available for review', () async {
    final assets = _Assets();
    final before = DuplicateResponseDto(duplicateId: 'group', assets: [...group.assets, _asset('c')]);
    final after = DuplicateResponseDto(duplicateId: 'group', assets: [...group.assets, _asset('d')]);
    var live = before;
    when(() => duplicates.getAssetDuplicates()).thenAnswer((_) async => [live]);
    when(() => review.api.assetsApi).thenReturn(assets);
    when(() => assets.deleteAssets(any())).thenAnswer((_) async {
      live = after;
    });
    await expectLater(review.resolve(before, {'c'}), throwsStateError);
    verifyNever(() => duplicates.deleteDuplicate(any()));
  });
  test('a rejected trash operation leaves the group intact', () async {
    final assets = _Assets();
    when(() => review.api.assetsApi).thenReturn(assets);
    when(() => assets.deleteAssets(any())).thenThrow(StateError('rejected'));
    await expectLater(review.resolve(group, {'b'}), throwsStateError);
    verifyNever(() => duplicates.deleteDuplicate(any()));
    verifyNever(() => duplicates.resolveDuplicates(any()));
  });
  test('reject every copy or unknown ids', () async {
    await expectLater(review.resolve(group, {'a', 'b'}), throwsStateError);
    await expectLater(review.resolve(group, {'x'}), throwsStateError);
    verifyNever(() => duplicates.resolveDuplicates(any()));
  });
  test('refuse when server no longer has trash', () async {
    when(() => features.trash).thenReturn(false);
    await expectLater(review.resolve(group, {'b'}), throwsStateError);
    verifyNever(() => duplicates.resolveDuplicates(any()));
  });
  test('missing keeper blocks resolution', () async {
    when(() => duplicates.getAssetDuplicates()).thenAnswer(
      (_) async => [
        DuplicateResponseDto(duplicateId: 'group', assets: [_asset('b')]),
      ],
    );
    await expectLater(review.resolve(group, {'b'}), throwsStateError);
    verifyNever(() => duplicates.resolveDuplicates(any()));
  });
  test('server rejection is an error', () async {
    when(
      () => duplicates.resolveDuplicates(any()),
    ).thenAnswer((_) async => [BulkIdResponseDto(id: 'group', success: false)]);
    await expectLater(review.resolve(group, {}), throwsStateError);
  });
  test('stack all copies then clear the duplicate marker without trashing', () async {
    final stacks = _Stacks();
    final assets = _Assets();
    when(() => review.api.stacksApi).thenReturn(stacks);
    when(() => review.api.assetsApi).thenReturn(assets);
    when(() => stacks.createStack(any())).thenAnswer((_) async => _Stack());
    when(() => assets.updateAssets(any())).thenAnswer((_) async {});
    await review.resolve(group, {}, stack: true);
    final stack = verify(() => stacks.createStack(captureAny())).captured.single as StackCreateDto;
    final update = verify(() => assets.updateAssets(captureAny())).captured.single as AssetBulkUpdateDto;
    expect(stack.assetIds, ['a', 'b']);
    expect(update.ids, stack.assetIds);
    expect(update.duplicateId.isPresent, isTrue);
    expect(update.duplicateId.value, isNull);
    verifyNever(() => duplicates.resolveDuplicates(any()));
  });
}
