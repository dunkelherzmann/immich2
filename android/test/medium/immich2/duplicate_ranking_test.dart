import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/immich2/utilities/duplicate_ranking.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/api.dart';

class _Asset extends Mock implements AssetResponseDto {}

AssetResponseDto _asset(String id, [ExifResponseDto? exif]) {
  final asset = _Asset();
  when(() => asset.id).thenReturn(id);
  when(() => asset.exifInfo).thenReturn(Optional.present(exif));
  return asset;
}

void main() {
  test('valid server suggestions take priority, including multiple keepers', () {
    final group = DuplicateResponseDto(
      duplicateId: 'group',
      assets: [
        _asset('a'),
        _asset('b'),
        _asset('c', ExifResponseDto(fileSizeInByte: const Optional.present(42))),
      ],
      suggestedKeepAssetIds: ['a', 'b'],
    );
    expect(suggestedKeepIds(group), {'a', 'b'});
    group.suggestedKeepAssetIds = ['missing'];
    expect(suggestedKeepIds(group), {'c'});
    group.suggestedKeepAssetIds = [];
    expect(suggestedKeepIds(group), {'c'});
  });

  test('size wins over richer metadata without changing the order', () {
    final large = _asset('large', ExifResponseDto(fileSizeInByte: const Optional.present(6823)));
    final small = _asset(
      'small',
      ExifResponseDto(fileSizeInByte: const Optional.present(2472), city: const Optional.present('León')),
    );
    final assets = [large, small];
    expect(suggestedKeeper(assets), same(large));
    expect(assets.first, same(large));
  });

  test('equal size prefers more truthy EXIF values', () {
    final richer = _asset(
      'richer',
      ExifResponseDto(fileSizeInByte: const Optional.present(12), city: const Optional.present('León')),
    );
    final empty = _asset(
      'empty',
      ExifResponseDto(
        fileSizeInByte: const Optional.present(12),
        city: const Optional.present(''),
        rating: const Optional.present(0),
        make: const Optional.present(null),
      ),
    );
    expect(suggestedKeeper([richer, empty]), same(richer));
  });

  test('absent EXIF counts as zero, last exact tie wins', () {
    final last = _asset('last');
    expect(suggestedKeeper([_asset('first', ExifResponseDto()), last]), same(last));
    expect(suggestedKeepIds(DuplicateResponseDto(duplicateId: 'empty')), isEmpty);
  });
}
