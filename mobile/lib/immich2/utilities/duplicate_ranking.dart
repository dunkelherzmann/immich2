import 'package:openapi/api.dart';

/// The web client honors all keepers suggested by the server.
Set<String> suggestedKeepIds(DuplicateResponseDto group) {
  final ids = group.assets.map((asset) => asset.id).toSet();
  final suggested = group.suggestedKeepAssetIds.toSet();
  if (suggested.isNotEmpty && ids.containsAll(suggested)) {
    return suggested;
  }
  if (group.assets.isEmpty) {
    return {};
  }
  return {suggestedKeeper(group.assets).id};
}

/// Fallback for missing suggestions, matching Immich's server/src/utils/duplicate.ts.
/// Its stable sort picks the last asset on an exact tie. Preserve the server order.
AssetResponseDto suggestedKeeper(List<AssetResponseDto> assets) {
  int size(AssetResponseDto asset) => asset.exifInfo.orElse(null)?.fileSizeInByte.orElse(null) ?? 0;
  int exifCount(AssetResponseDto asset) =>
      asset.exifInfo.orElse(null)?.toJson().values.where((v) => v != null && v != false && v != 0 && v != '').length ??
      0;

  return assets.reduce((best, candidate) {
    final bySize = size(candidate).compareTo(size(best));
    if (bySize != 0) {
      return bySize > 0 ? candidate : best;
    }
    return exifCount(candidate) >= exifCount(best) ? candidate : best;
  });
}
