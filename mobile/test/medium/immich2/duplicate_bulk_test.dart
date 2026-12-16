import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/immich2/utilities/duplicate_bulk.dart';
import 'package:immich_mobile/immich2/utilities/duplicates.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/api.dart';

import '../../service.mocks.dart';

class _Duplicates extends Mock implements DuplicatesApi {}

class _Assets extends Mock implements AssetsApi {}

class _Asset extends Mock implements AssetResponseDto {}

class _Review extends Mock implements DuplicateReview {}

AssetResponseDto _asset(String id, {String? checksum}) {
  final asset = _Asset();
  when(() => asset.id).thenReturn(id);
  when(() => asset.ownerId).thenReturn('owner');
  when(() => asset.checksum).thenReturn(checksum ?? 'hash-$id');
  return asset;
}

DuplicateResponseDto _group(int i) => DuplicateResponseDto(
  duplicateId: 'group-$i',
  assets: [_asset('copy-$i'), _asset('keeper-$i')],
  suggestedKeepAssetIds: ['keeper-$i'],
);

void main() {
  late _Review review;
  late _Duplicates duplicates;
  late _Assets assets;
  late List<DuplicateResponseDto> groups;
  setUpAll(() {
    registerFallbackValue(BulkIdsDto());
    registerFallbackValue(AssetBulkDeleteDto());
  });
  setUp(() {
    review = _Review();
    duplicates = _Duplicates();
    assets = _Assets();
    groups = [_group(0)];
    final api = MockApiService();
    when(() => review.api).thenReturn(api);
    when(() => api.assetsApi).thenReturn(assets);
    when(() => api.duplicatesApi).thenReturn(duplicates);
    when(() => review.load()).thenAnswer((_) async => groups);
    when(() => review.canTrash()).thenAnswer((_) async => true);
    when(() => duplicates.deleteDuplicates(any())).thenAnswer((_) async {});
    when(() => assets.deleteAssets(any())).thenAnswer((_) async {});
  });

  test('342 groups only trash nonkeepers, in batches, ignoring new groups', () async {
    groups = List.generate(342, _group);
    when(() => review.load()).thenAnswer((_) async => [_group(999), ...groups.reversed]);
    await resolveBulk(review, groups, keepAll: false);
    final calls = verify(() => assets.deleteAssets(captureAny())).captured.cast<AssetBulkDeleteDto>();
    expect(calls.map((c) => c.ids.length), [100, 100, 100, 42]);
    expect(calls.every((c) => c.force.value == false), isTrue);
    expect(calls.expand((c) => c.ids), List.generate(342, (i) => 'copy-$i'));
    verifyNever(() => duplicates.deleteDuplicates(any()));
    verify(() => review.load()).called(4);
  });

  test('keep all only clears group markers, even when trash is disabled', () async {
    when(() => review.canTrash()).thenAnswer((_) async => false);
    await resolveBulk(review, groups, keepAll: true);
    verifyNever(() => assets.deleteAssets(any()));
    verify(() => duplicates.deleteDuplicates(BulkIdsDto(ids: ['group-0']))).called(1);
  });

  test('all suggested keepers are protected', () async {
    groups.single.suggestedKeepAssetIds = ['copy-0', 'keeper-0'];
    await resolveBulk(review, groups, keepAll: false);
    verifyNever(() => assets.deleteAssets(any()));
  });

  test('changed suggestion, bytes, missing group and overlapping assets all block trash', () async {
    for (final current in [
      [
        _group(0)..suggestedKeepAssetIds = ['copy-0'],
      ],
      [_group(0)..assets[1] = _asset('keeper-0', checksum: 'new')],
      <DuplicateResponseDto>[],
      [_group(0), _group(1)..assets[0] = _asset('keeper-0')],
    ]) {
      when(() => review.load()).thenAnswer((_) async => current);
      await expectLater(resolveBulk(review, groups, keepAll: false), throwsStateError);
    }
    verifyNever(() => assets.deleteAssets(any()));
    verifyNever(() => duplicates.deleteDuplicates(any()));
  });

  test('disabled trash stops the operation', () async {
    when(() => review.canTrash()).thenAnswer((_) async => false);
    await expectLater(resolveBulk(review, groups, keepAll: false), throwsStateError);
    verifyNever(() => assets.deleteAssets(any()));
    verifyNever(() => duplicates.deleteDuplicates(any()));
  });

  test('failed trash leaves markers intact', () async {
    when(() => assets.deleteAssets(any())).thenThrow(StateError('rejected'));
    await expectLater(resolveBulk(review, groups, keepAll: false), throwsStateError);
    verifyNever(() => duplicates.deleteDuplicates(any()));
  });

  for (final removeKeeper in [true, false]) {
    test('recheck a partially trashed group before the second request (keeper removed: $removeKeeper)', () async {
      groups = List.generate(100, (i) => _group(i)..assets.addAll(List.generate(5, (j) => _asset('extra-$i-$j'))));
      final server = [...groups];
      when(() => review.load()).thenAnswer((_) async => server);
      when(() => assets.deleteAssets(any())).thenAnswer((call) async {
        final ids = (call.positionalArguments.single as AssetBulkDeleteDto).ids.toSet();
        for (final group in server) {
          group.assets.removeWhere((asset) => ids.contains(asset.id));
        }
        server.removeWhere((group) => group.assets.length < 2);
        // Group 83 has lost two of its six discards but still has its keeper.
        if (removeKeeper) {
          server.first.assets.removeWhere((asset) => asset.id == 'keeper-83');
          server.first.suggestedKeepAssetIds = [server.first.assets.first.id];
        }
      });
      final operation = resolveBulk(review, groups, keepAll: false);
      if (removeKeeper) {
        await expectLater(operation, throwsStateError);
      } else {
        await operation;
      }
      final calls = verify(() => assets.deleteAssets(captureAny())).captured.cast<AssetBulkDeleteDto>();
      expect(calls.map((call) => call.ids.length), removeKeeper ? [500] : [500, 100]);
      verify(() => review.load()).called(2);
    });
  }

  test('a new member arriving during trash stays visible with the sole keeper', () async {
    when(() => assets.deleteAssets(any())).thenAnswer((_) async {
      groups.single.assets[0] = _asset('new');
    });
    await resolveBulk(review, groups, keepAll: false);
    verify(() => assets.deleteAssets(any())).called(1);
    verifyNever(() => duplicates.deleteDuplicates(any()));
  });

  for (final added in [true, false]) {
    test('recheck multiple surviving keepers before clearing markers (new member: $added)', () async {
      groups.single.assets.add(_asset('second'));
      groups.single.suggestedKeepAssetIds.add('second');
      when(() => assets.deleteAssets(any())).thenAnswer((_) async {
        groups.single.assets.removeAt(0);
        if (added) {
          groups.single.assets.add(_asset('new'));
        }
      });
      final operation = resolveBulk(review, groups, keepAll: false);
      if (added) {
        await expectLater(operation, throwsStateError);
        verifyNever(() => duplicates.deleteDuplicates(any()));
      } else {
        await operation;
        verify(() => duplicates.deleteDuplicates(BulkIdsDto(ids: ['group-0']))).called(1);
      }
      verify(() => review.load()).called(2);
    });
  }

  test('a change after the first batch blocks the next', () async {
    groups = List.generate(101, _group);
    when(() => assets.deleteAssets(any())).thenAnswer((_) async {
      when(() => review.load()).thenAnswer((_) async => []);
    });
    await expectLater(resolveBulk(review, groups, keepAll: false), throwsStateError);
    verify(() => assets.deleteAssets(any())).called(1);
    verifyNever(() => duplicates.deleteDuplicates(any()));
  });
}
