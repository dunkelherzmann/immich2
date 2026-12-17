import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/services/timeline.service.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/utilities/large_files.dart';
import 'package:immich_mobile/presentation/widgets/asset_viewer/asset_viewer.page.dart';
import 'package:immich_mobile/presentation/widgets/images/remote_image_provider.dart';
import 'package:immich_mobile/providers/api.provider.dart';
import 'package:immich_mobile/providers/infrastructure/asset.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/infrastructure/timeline.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/routing/router.dart';
import 'package:immich_mobile/utils/bytes_units.dart';
import 'package:immich_mobile/utils/image_url_builder.dart';
import 'package:immich_mobile/widgets/common/location_picker.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:openapi/api.dart' as api;

class ServerAssetsPage extends ConsumerStatefulWidget {
  const ServerAssetsPage({super.key, required this.location});
  final bool location;

  @override
  ConsumerState<ServerAssetsPage> createState() => _ServerAssetsState();
}

bool eligibleUtilityAsset(api.AssetResponseDto asset, String owner) =>
    asset.ownerId == owner && !asset.isTrashed && asset.visibility == api.AssetVisibility.timeline;

List<LargeFile> visibleOriginals(List<LargeFile> candidates, List<api.AssetResponseDto> current, String owner) {
  final visible = {
    for (final item in current)
      if (eligibleUtilityAsset(item, owner)) item.id,
  };
  return candidates.where((row) => visible.contains(row.asset.id)).toList();
}

LatLng? assetPoint(api.AssetResponseDto asset) {
  final exif = asset.exifInfo.orElse(null);
  final lat = exif?.latitude.orElse(null);
  final lng = exif?.longitude.orElse(null);
  return lat == null || lng == null ? null : LatLng(lat, lng);
}

class _ServerAssetsState extends ConsumerState<ServerAssetsPage> {
  List<LargeFile> _large = [];
  final _items = <String, api.AssetResponseDto>{};
  final _selected = <String>{};
  late final String? _owner;
  int? _next = 1;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _owner = ref.read(currentUserProvider)?.id;
    unawaited(_load());
  }

  bool get _active => mounted && _owner != null && ref.read(currentUserProvider)?.id == _owner;

  Future<void> _load({bool reset = false}) async {
    if (_busy || !_active) {
      return;
    }
    setState(() {
      _busy = true;
      _failed = false;
      if (reset) {
        _items.clear();
        _large = [];
        _next = 1;
      }
    });
    try {
      if (!widget.location) {
        _next = null;
        final client = ref.read(apiServiceProvider);
        final candidates = await largestOriginals(ref.read(driftProvider), _owner!);
        if (!_active) {
          return;
        }
        if (candidates.isEmpty) {
          _large = [];
          return;
        }
        // Verify current visibility even if another device just locked an original.
        final response = await client.searchApi.searchAssets(largeFileQuery(candidates.map((row) => row.asset.id)));
        if (!_active) {
          return;
        }
        if (response == null) {
          throw StateError('Missing visibility response');
        }
        _large = visibleOriginals(candidates, response.assets.items, _owner);
        return;
      }
      final response = await ref
          .read(apiServiceProvider)
          .searchApi
          .searchAssets(
            api.MetadataSearchDto(
              page: api.Optional.present(_next),
              withExif: const api.Optional.present(true),
              visibility: const api.Optional.present(api.AssetVisibility.timeline),
            ),
          );
      final assets = response?.assets.items;
      if (!_active) {
        return;
      }
      if (assets == null) {
        throw StateError('Empty search response');
      }
      _next = int.tryParse(response?.assets.nextPage ?? '');
      for (final item in assets) {
        if (eligibleUtilityAsset(item, _owner!)) {
          _items[item.id] = item;
        }
      }
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _open(RemoteAsset asset) async {
    AssetViewer.setAsset(ref, asset);
    await context.pushRoute(
      AssetViewerRoute(
        initialIndex: 0,
        timelineService: ref.read(timelineFactoryProvider).fromAssets([asset], TimelineOrigin.deepLink),
      ),
    );
    if (_active) {
      await _load(reset: true);
    }
  }

  Future<void> _edit() async {
    if (!_active || _busy || _selected.isEmpty) {
      return;
    }
    final ids = _selected.toList();
    final initial = assetPoint(_items[ids.first]!);
    final point = await showLocationPicker(context: context, initialLatLng: initial);
    if (!mounted || !_active || point == null) {
      return;
    }
    final t = context.t;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ids.length == 1 ? t.edit_location : t.update_location_action_prompt(count: ids.length)),
        content: Text('${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.save)),
        ],
      ),
    );
    if (!_active || confirm != true) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(assetServiceProvider).update(ids, location: .some(point));
      if (!mounted || !_active) {
        return;
      }
      for (final id in ids) {
        final exif = _items[id]!.exifInfo.orElse(null) ?? api.ExifResponseDto();
        exif.latitude = api.Optional.present(point.latitude);
        exif.longitude = api.Optional.present(point.longitude);
        exif.city = const api.Optional.absent();
        _items[id]!.exifInfo = api.Optional.present(exif);
      }
      _selected.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ids.length == 1 ? t.saved : t.edit_location_action_prompt(count: ids.length))),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.errors.unable_to_update_location)));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Widget _largeRow(LargeFile file) => ListTile(
    leading: _thumbnail(file.asset.id, file.asset.thumbHash),
    title: Text(file.asset.name),
    subtitle: Text(formatBytes(file.bytes)),
    onTap: () => _open(file.asset),
  );

  Widget _thumbnail(String id, String? hash) => Image(
    image: RemoteImageProvider(url: getThumbnailUrlForRemoteId(id, thumbhash: hash)),
    width: 56,
    height: 56,
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
  );

  Widget _row(api.AssetResponseDto asset) {
    final t = context.t;
    final exif = asset.exifInfo.orElse(null);
    final point = assetPoint(asset);
    final label = point == null
        ? t.gps_missing
        : exif?.city.orElse(null) ?? '${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)}';
    final selected = _selected.contains(asset.id);
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: asset.originalFileName,
      child: InkWell(
        onTap: _busy
            ? null
            : () => setState(() {
                if (!_selected.remove(asset.id)) {
                  _selected.add(asset.id);
                }
              }),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _thumbnail(asset.id, asset.thumbhash),
            PositionedDirectional(
              start: 8,
              top: 8,
              child: CircleAvatar(
                radius: 14,
                backgroundColor: selected ? colors.primary : colors.surface,
                child: selected ? Icon(Icons.check, size: 20, color: colors.onPrimary) : null,
              ),
            ),
            PositionedDirectional(
              start: 6,
              end: 6,
              bottom: 6,
              child: Align(
                alignment: AlignmentDirectional.bottomStart,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(10)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer(int count) {
    final t = context.t;
    if (_busy) {
      return Center(
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ExcludeSemantics(child: CircularProgressIndicator()),
              const SizedBox(height: 12),
              Text(t.loading),
            ],
          ),
        ),
      );
    }
    if (_failed) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t.login_form_server_error),
          TextButton(onPressed: _load, child: Text(t.retry)),
        ],
      );
    }
    if (_next != null) {
      return TextButton(onPressed: _load, child: Text(t.load_more));
    }
    return count == 0 ? Center(child: Text(t.no_assets_to_show)) : const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final items = _items.values.toList(growable: false);
    final count = widget.location ? items.length : _large.length;
    if (_owner == null || ref.watch(currentUserProvider)?.id != _owner) {
      return const SizedBox.shrink();
    }
    return Scaffold(
      appBar: AppBar(centerTitle: false, title: Text(widget.location ? t.manage_geolocation : t.review_large_files)),
      body: SafeArea(
        child: count == 0
            ? Center(child: _footer(count))
            : CustomScrollView(
                slivers: [
                  if (widget.location)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          mainAxisExtent: 100 + MediaQuery.textScalerOf(context).scale(26),
                        ),
                        itemCount: count,
                        itemBuilder: (_, index) => _row(items[index]),
                      ),
                    )
                  else
                    SliverList.builder(itemCount: count, itemBuilder: (_, index) => _largeRow(_large[index])),
                  SliverToBoxAdapter(child: _footer(count)),
                ],
              ),
      ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton.icon(
                  onPressed: _busy ? null : _edit,
                  icon: const Icon(Icons.edit_location_alt_outlined),
                  label: Text('${t.location_picker_choose_on_map} (${_selected.length})'),
                ),
              ),
            ),
    );
  }
}

// The server rejects legacy filters alongside filter, even empty lists.
api.MetadataSearchDto largeFileQuery(Iterable<String> ids) => api.MetadataSearchDto(
  albumIds: const api.Optional.absent(),
  personIds: const api.Optional.absent(),
  tagIds: const api.Optional.absent(),
  size: const api.Optional.present(250),
  filter: api.Optional.present(
    api.SearchFilter(
      visibility: api.Optional.present(
        api.EnumFilterAssetVisibility(
          in_: const api.Optional.absent(),
          notIn: const api.Optional.absent(),
          eq: const api.Optional.present(api.AssetVisibility.timeline),
        ),
      ),
      or: api.Optional.present([
        for (final id in ids)
          api.SearchFilterBranch(id: api.Optional.present(api.IdFilter(eq: api.Optional.present(id)))),
      ]),
    ),
  ),
);
