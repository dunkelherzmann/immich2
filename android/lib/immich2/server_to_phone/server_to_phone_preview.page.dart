// Immich²: Server → phone, the list (SPECIFICATION.md §3.4–3.5, design/layout.md, mockup frames 6–10 and 15).
// Like upstream's CleanupPreview, but on upstream's Timeline with a sliver app bar that fades while selecting (as
// ImmichSliverAppBar does), upstream's multiselect and day/month check-circles, and upstream's bottom sheet holding
// one action, Download. Upstream's timeline has no "Select all", so there is none here.
import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/enums.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/timeline.model.dart';
import 'package:immich_mobile/domain/services/timeline.service.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/server_to_phone/download.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/server_to_phone.provider.dart';
import 'package:immich_mobile/presentation/actions/action.dart';
import 'package:immich_mobile/presentation/actions/action.widget.dart';
import 'package:immich_mobile/presentation/widgets/bottom_sheet/base_bottom_sheet.widget.dart';
import 'package:immich_mobile/presentation/widgets/timeline/timeline.widget.dart';
import 'package:immich_mobile/providers/infrastructure/timeline.provider.dart';
import 'package:immich_mobile/providers/timeline/multiselect.provider.dart';
import 'package:immich_mobile/utils/bytes_units.dart';
import 'package:immich_mobile/widgets/common/immich_toast.dart';
import 'package:logging/logging.dart';

typedef _DownloadHandler = Future<void> Function(WidgetRef ref, List<BaseAsset> selected);

@RoutePage()
class ServerToPhonePreviewPage extends ConsumerStatefulWidget {
  const ServerToPhonePreviewPage({super.key});

  @override
  ConsumerState<ServerToPhonePreviewPage> createState() => _ServerToPhonePreviewPageState();
}

class _ServerToPhonePreviewPageState extends ConsumerState<ServerToPhonePreviewPage> {
  final _log = Logger('Immich2ServerToPhonePreview');

  Future<void> _download(WidgetRef scopedRef, List<BaseAsset> selected) async {
    final notifier = ref.read(immich2ServerToPhoneProvider.notifier);
    final ids = selected.map((a) => a is RemoteAsset ? a.id : null).whereType<String>().toSet();
    final assets = (ref.read(immich2ServerToPhoneProvider).missing ?? const [])
        .where((a) => ids.contains(a.id))
        .toList(growable: false);
    if (assets.isEmpty) {
      return;
    }

    try {
      await notifier.checkSpace(assets);
    } on Immich2NotEnoughSpaceException catch (e) {
      if (mounted) {
        ImmichToast.show(
          context: context,
          msg: context.t.immich2_not_enough_space(needed: formatBytes(e.neededBytes), free: formatBytes(e.freeBytes)),
          toastType: ToastType.error,
        );
      }
      return;
    } catch (e, s) {
      _log.severe('Could not check the free space', e, s);
    }
    if (!mounted) {
      return;
    }

    // Queued: upstream's Download page and notification show the progress; the selection ends here.
    scopedRef.read(multiSelectProvider.notifier).reset();
    final Immich2DownloadResult result;
    try {
      result = await notifier.download(assets);
    } on Immich2NotEnoughSpaceException catch (e) {
      if (mounted) {
        ImmichToast.show(
          context: context,
          msg: context.t.immich2_not_enough_space(needed: formatBytes(e.neededBytes), free: formatBytes(e.freeBytes)),
          toastType: ToastType.error,
        );
      }
      return;
    } catch (e, s) {
      _log.severe('Could not download', e, s);
      if (mounted) {
        ImmichToast.show(context: context, msg: context.t.scaffold_body_error_occurred, toastType: ToastType.error);
      }
      return;
    }
    if (!mounted) {
      return;
    }

    // Saved and gone leave the list; differs, failed and cancelled stay (Download again retries them).
    notifier.removeFromList([
      for (final MapEntry(:key, :value) in result.statuses.entries)
        if (value == Immich2DownloadStatus.saved || value == Immich2DownloadStatus.gone) key,
    ]);
    final values = result.statuses.values;
    if (values.contains(Immich2DownloadStatus.savedMismatch)) {
      ImmichToast.show(context: context, msg: context.t.immich2_file_differs, toastType: ToastType.error);
    } else if (values.contains(Immich2DownloadStatus.differs) || values.contains(Immich2DownloadStatus.failed)) {
      ImmichToast.show(context: context, msg: context.t.download_failed, toastType: ToastType.error);
    } else if (result.count > 0) {
      ImmichToast.show(
        context: context,
        msg: context.t.immich2_downloaded_to_albums(count: result.count, albums: result.albums),
        toastType: ToastType.success,
      );
    } else if (values.contains(Immich2DownloadStatus.gone)) {
      ImmichToast.show(context: context, msg: context.t.immich2_no_longer_on_server);
    }
    // Nothing left: the Preview closes and the page says so ("No assets to show", frame 11); the toast stays in sight.
    // Its own route is removed, not the top one: the Download page may be open over it.
    if (ref.read(immich2ServerToPhoneProvider).missing?.isEmpty ?? false) {
      context.router.removeRoute(context.routeData);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = ref.watch(immich2ServerToPhoneProvider.select((s) => s.remote.length));

    return Scaffold(
      body: ProviderScope(
        overrides: [
          timelineServiceProvider.overrideWith((ref) {
            final assets = ref.watch(immich2ServerToPhoneProvider.select((s) => s.remote));
            final timelineService = ref
                .watch(timelineFactoryProvider)
                .fromAssetsWithBuckets(assets.cast<BaseAsset>(), TimelineOrigin.search);
            ref.onDispose(timelineService.dispose);
            return timelineService;
          }),
        ],
        child: Timeline(
          appBar: _PreviewSliverAppBar(count: count),
          bottomSheet: _DownloadBottomSheet(onDownload: _download),
          groupBy: GroupAssetsBy.day,
          showStorageIndicator: true,
        ),
      ),
    );
  }
}

/// The title bar: centred like CleanupPreview's, fading out while selecting as upstream's ImmichSliverAppBar does.
class _PreviewSliverAppBar extends ConsumerWidget {
  final int count;

  const _PreviewSliverAppBar({required this.count});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMultiSelectEnabled = ref.watch(multiSelectProvider.select((s) => s.isEnabled));

    return SliverIgnorePointer(
      ignoring: isMultiSelectEnabled,
      sliver: SliverAnimatedOpacity(
        duration: Durations.medium1,
        opacity: isMultiSelectEnabled ? 0 : 1,
        sliver: SliverAppBar(
          backgroundColor: context.colorScheme.surface,
          surfaceTintColor: context.colorScheme.surfaceTint,
          elevation: 0,
          scrolledUnderElevation: 1.0,
          floating: true,
          snap: true,
          centerTitle: true,
          title: Text(context.t.immich2_not_on_this_phone(count: count)),
        ),
      ),
    );
  }
}

class _DownloadBottomSheet extends StatelessWidget {
  final _DownloadHandler onDownload;

  const _DownloadBottomSheet({required this.onDownload});

  @override
  Widget build(BuildContext context) {
    return BaseBottomSheet(
      initialChildSize: 0.23,
      minChildSize: 0.23,
      maxChildSize: 0.4,
      shouldCloseOnMinExtent: false,
      actions: [ActionColumnButton(action: _Immich2DownloadAction(onDownload: onDownload))],
    );
  }
}

class _Immich2DownloadAction extends AssetActionBuilder {
  final _DownloadHandler onDownload;

  const _Immich2DownloadAction({required this.onDownload}) : super(source: ActionSource.timeline);

  @override
  ActionItem? create(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(assetsActionProvider(source)).toList(growable: false);
    if (selected.isEmpty) {
      return null;
    }
    return ActionItem(icon: Icons.download, label: context.t.download, onAction: () => onDownload(ref, selected));
  }
}
