import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/utilities/duplicate_bulk.dart';
import 'package:immich_mobile/immich2/utilities/duplicate_ranking.dart';
import 'package:immich_mobile/immich2/utilities/scan_page.dart';
import 'package:immich_mobile/presentation/widgets/images/remote_image_provider.dart';
import 'package:immich_mobile/providers/api.provider.dart';
import 'package:immich_mobile/services/api.service.dart';
import 'package:immich_mobile/utils/bytes_units.dart';
import 'package:openapi/api.dart';

class DuplicateReview {
  const DuplicateReview(this.api);
  final ApiService api;

  Future<List<DuplicateResponseDto>> load() async {
    final groups = await api.duplicatesApi.getAssetDuplicates();
    if (groups == null) {
      throw StateError('Missing duplicate groups');
    }
    return groups.where((g) => g.assets.length > 1).toList();
  }

  Future<bool> canTrash() async => (await api.serverInfoApi.getServerFeatures())?.trash == true;

  Future<void> resolve(DuplicateResponseDto group, Set<String> trash, {bool stack = false}) async {
    final ids = group.assets.map((a) => a.id).toSet();
    if (!ids.containsAll(trash) || ids.length <= trash.length || stack && trash.isNotEmpty) {
      throw StateError('Invalid duplicate selection');
    }
    // The server ignores missing IDs. Recheck that the intended keeper is still present.
    Future<void> checkMembers(Set<String> expected) async {
      final current = (await load()).where((g) => g.duplicateId == group.duplicateId).singleOrNull;
      if (current == null || !setEquals(current.assets.map((a) => a.id).toSet(), expected)) {
        throw StateError('Duplicate group changed');
      }
    }

    await checkMembers(ids);
    if (stack) {
      final result = await api.stacksApi.createStack(StackCreateDto(assetIds: ids.toList()));
      if (result == null) {
        throw StateError('Stack not created');
      }
      // Stacked assets disappear from duplicate queries, so clear their group as the web client does.
      await api.assetsApi.updateAssets(
        AssetBulkUpdateDto(ids: ids.toList(), duplicateId: const Optional.present(null)),
      );
      return;
    }
    if (trash.isNotEmpty) {
      if (!await canTrash()) {
        throw StateError('Trash unavailable');
      }
      // Resolving a group with one keeper can share that original through the discarded
      // copies' albums. Move only the selected copies to Trash, then clear the group.
      await api.assetsApi.deleteAssets(AssetBulkDeleteDto(ids: trash.toList(), force: const Optional.present(false)));
      // Immich cleans singletons on reload. A new match may have joined during the move.
      final kept = ids.difference(trash);
      if (kept.length > 1) {
        await checkMembers(kept);
        await api.duplicatesApi.deleteDuplicate(group.duplicateId);
      }
      return;
    }
    final selection = DuplicateResolveGroupDto(
      duplicateId: group.duplicateId,
      keepAssetIds: ids.difference(trash).toList(),
      trashAssetIds: trash.toList(),
    );
    final result = await api.duplicatesApi.resolveDuplicates(DuplicateResolveDto(groups: [selection]));
    if (result?.singleOrNull?.id != group.duplicateId || result?.singleOrNull?.success != true) {
      throw StateError('Duplicate group unresolved');
    }
  }
}

class DuplicatesPage extends ConsumerStatefulWidget {
  const DuplicatesPage({super.key});

  @override
  ConsumerState<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends ConsumerState<DuplicatesPage> {
  late final _review = DuplicateReview(ref.read(apiServiceProvider));
  final _trash = <String>{};
  List<DuplicateResponseDto> _groups = [];
  int _index = 0;
  bool _busy = false;
  bool _failed = false;
  bool _canTrash = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool retryGroup = false}) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final groups = await _review.load();
      final canTrash = groups.isNotEmpty && await _review.canTrash();
      if (!mounted) {
        return;
      }
      final previous = _groups.isEmpty ? null : _groups[_index];
      final next = groups.indexWhere((g) => g.duplicateId == previous?.duplicateId);
      // A retry must not reverse a manual choice, even when both filenames match.
      final preserve =
          retryGroup &&
          _canTrash &&
          canTrash &&
          previous != null &&
          next >= 0 &&
          setEquals(
            previous.assets.map((a) => (a.id, a.checksum)).toSet(),
            groups[next].assets.map((a) => (a.id, a.checksum)).toSet(),
          );
      _groups = groups;
      _canTrash = canTrash;
      _index = next < 0 ? 0 : next;
      if (!preserve) {
        _suggest();
      }
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _suggest() {
    _trash.clear();
    if (_groups.isEmpty || !_canTrash) {
      return;
    }
    final group = _groups[_index];
    final keep = suggestedKeepIds(group);
    _trash.addAll(group.assets.map((a) => a.id).where((id) => !keep.contains(id)));
  }

  Future<void> _bulk({required bool keepAll}) async {
    if (_busy || _groups.isEmpty || (!keepAll && !_canTrash)) {
      return;
    }
    final groups = List<DuplicateResponseDto>.of(_groups);
    final t = context.t;
    final title = keepAll ? t.keep_all : t.deduplicate_all;
    final total = groups.fold<int>(0, (n, g) => n + g.assets.length);
    final trash = keepAll ? 0 : total - groups.fold<int>(0, (n, g) => n + suggestedKeepIds(g).length);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              keepAll
                  ? t.bulk_keep_duplicates_confirmation(count: total)
                  : t.bulk_trash_duplicates_confirmation(count: trash),
            ),
            const SizedBox(height: 16),
            Text('${t.duplicates} (${groups.length})'),
            Text('${t.keep} (${total - trash})'),
            Text('${t.trash} ($trash)'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
          FilledButton(
            style: keepAll
                ? null
                : FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(title),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await resolveBulk(_review, groups, keepAll: keepAll);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.errors.unable_to_resolve_duplicate)));
      }
    } finally {
      // A failure can follow a successful chunk. Always reload before offering another action.
      if (mounted) {
        await _load();
      }
    }
  }

  Future<void> _resolve({bool stack = false, bool keepAll = false}) async {
    if (_busy) {
      return;
    }
    final group = _groups[_index];
    final t = context.t;
    final selection = keepAll || stack ? <String>{} : Set.of(_trash);
    if (selection.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(t.control_bottom_app_bar_trash_from_immich),
          content: Text(group.assets.where((a) => _trash.contains(a.id)).map((a) => a.originalFileName).join('\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text('${t.trash} (${_trash.length})')),
          ],
        ),
      );
      if (!mounted || confirmed != true) {
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await _review.resolve(group, selection, stack: stack);
      if (!mounted) {
        return;
      }
      _groups.removeAt(_index);
      if (_index > 0 && _index == _groups.length) {
        _index--;
      }
      _suggest();
    } catch (_) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(t.errors.unable_to_resolve_duplicate),
          action: SnackBarAction(
            label: t.retry,
            onPressed: () {
              if (mounted && !_busy) {
                unawaited(_load(retryGroup: true));
              }
            },
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _move(int delta) => setState(() {
    _index += delta;
    _suggest();
  });

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Scaffold(
      appBar: AppBar(
        title: Text(t.duplicates),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ScanPage())),
            icon: const Icon(Icons.image_search),
            label: Text(t.scan),
          ),
        ],
      ),
      body: SafeArea(
        child: _busy
            ? Center(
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
              )
            : _failed
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(t.login_form_server_error),
                    FilledButton(onPressed: () => _load(retryGroup: true), child: Text(t.retry)),
                  ],
                ),
              )
            : _groups.isEmpty
            ? Center(child: Text(t.no_duplicates_found))
            : _compare(_groups[_index]),
      ),
    );
  }

  Widget _compare(DuplicateResponseDto group) {
    final t = context.t;
    return ListView(
      key: ValueKey(group.duplicateId),
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            if (_canTrash)
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _bulk(keepAll: false),
                label: Text(t.deduplicate_all),
              ),
            TextButton.icon(
              icon: const Icon(Icons.done_all),
              onPressed: () => _bulk(keepAll: true),
              label: Text(t.keep_all),
            ),
          ],
        ),
        const Divider(),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            TextButton(onPressed: _index > 0 ? () => _move(-1) : null, child: Text(t.previous)),
            Text('${_index + 1} / ${_groups.length}'),
            TextButton(onPressed: _index + 1 < _groups.length ? () => _move(1) : null, child: Text(t.next)),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 16,
              children: [
                for (final asset in group.assets)
                  SizedBox(width: width < 280 ? width : (width - 12) / 2, child: _tile(asset, group.assets.length)),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(onPressed: () => _resolve(keepAll: true), child: Text(t.keep_all)),
            OutlinedButton(onPressed: () => _resolve(stack: true), child: Text(t.stack)),
            if (_canTrash)
              FilledButton(onPressed: _trash.isEmpty ? null : _resolve, child: Text('${t.trash} (${_trash.length})')),
          ],
        ),
      ],
    );
  }

  Widget _tile(AssetResponseDto asset, int count) {
    final size = asset.exifInfo.orElse(null)?.fileSizeInByte.orElse(null);
    final marked = _trash.contains(asset.id);
    final t = context.t;
    final enabled = marked || _trash.length < count - 1;
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image(
              image: RemoteImageProvider.thumbnail(assetId: asset.id, thumbhash: asset.thumbhash ?? ''),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(asset.originalFileName, textAlign: TextAlign.center),
        if (size != null) Text(formatBytes(size), style: Theme.of(context).textTheme.bodySmall),
        if (_canTrash)
          FilterChip(
            selected: !marked,
            label: Text(
              marked ? t.trash : t.keep,
              semanticsLabel: '${asset.originalFileName}, ${marked ? t.trash : t.keep}',
            ),
            onSelected: enabled
                ? (keep) => setState(() {
                    if (keep) {
                      _trash.remove(asset.id);
                    } else {
                      _trash.add(asset.id);
                    }
                  })
                : null,
          ),
      ],
    );
  }
}
