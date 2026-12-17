import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/extensions/theme_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_picker.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_plan.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_sync.provider.dart';
import 'package:immich_mobile/immich2/server_to_phone/server_download_icon.dart';
import 'package:immich_mobile/immich2/server_to_phone/server_to_phone_settings.dart';
import 'package:immich_mobile/pages/backup/backup.page.dart' show BackupFooter;
import 'package:immich_mobile/widgets/backup/backup_info_card.dart';

class AlbumDashboard extends ConsumerStatefulWidget {
  const AlbumDashboard({super.key});

  @override
  ConsumerState<AlbumDashboard> createState() => _AlbumDashboardState();
}

class _AlbumDashboardState extends ConsumerState<AlbumDashboard> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_refresh()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_refresh());
    }
  }

  Future<void> _refresh() async {
    if (mounted && !ref.read(albumSyncProvider).busy) {
      await ref.read(albumSyncProvider.notifier).refresh();
    }
  }

  Future<void> _select(List<ServerAlbum> albums, Set<String> selected) async {
    final ids = await Navigator.of(context).push<Set<String>>(
      MaterialPageRoute(
        builder: (_) => ServerAlbumPicker(albums: albums, selected: selected),
      ),
    );
    if (mounted && ids != null) {
      await ref.read(albumSyncProvider.notifier).setSelected(ids);
    }
  }

  Future<void> _manual() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: FittedBox(fit: BoxFit.scaleDown, child: Text(context.t.immich2_server_to_phone)),
          ),
          body: const ServerToPhoneSettings(),
        ),
      ),
    );
    await _refresh();
  }

  void _details() {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Consumer(
            builder: (context, ref, _) {
              final missing = ref.watch(albumSyncProvider).plan?.missing;
              return Scaffold(
                appBar: AppBar(title: Text(context.t.backup_controller_page_remainder)),
                body: missing == null || missing.isEmpty
                    ? Center(child: Text(context.t.no_assets_to_show))
                    : ListView.builder(
                        itemCount: missing.length,
                        itemBuilder: (_, index) {
                          final asset = missing[index];
                          return ListTile(title: Text(asset.name), subtitle: Text(asset.firstAlbum?.name ?? ''));
                        },
                      ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(albumSyncProvider);
    final plan = state.plan;
    final t = context.t;
    final albums = state.albums;
    final names = albums?.where((a) => state.selected.contains(a.id)).map((a) => a.name).join(', ') ?? '';
    final canEnable = names.isNotEmpty && !state.busy && state.error == null;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          if (state.busy) const LinearProgressIndicator(),
          if (state.error case final error?)
            ListTile(
              title: Text(error, style: TextStyle(color: context.colorScheme.error)),
              trailing: TextButton(onPressed: state.busy ? null : _refresh, child: Text(t.retry)),
            ),
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: context.colorScheme.outlineVariant),
            ),
            elevation: 0,
            child: ListTile(
              minVerticalPadding: 18,
              title: Text(t.immich2_server_albums, style: context.textTheme.titleMedium),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  albums == null
                      ? '—'
                      : names.isEmpty
                      ? t.backup_controller_page_none_selected
                      : '${t.backup_controller_page_backup_selected}$names',
                  style: context.textTheme.labelLarge?.copyWith(color: context.primaryColor),
                ),
              ),
              trailing: ElevatedButton(
                onPressed: albums == null || state.busy ? null : () => _select(albums, state.selected),
                child: Text(t.select, style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ),
          if (plan != null && names.isNotEmpty) ...[
            BackupInfoCard(title: t.total, subtitle: t.backup_controller_page_total_sub, info: plan.total.toString()),
            BackupInfoCard(
              title: t.on_this_device,
              subtitle: t.immich2_already_on_device,
              info: (plan.total - plan.missing.length).toString(),
              isLoading: state.busy,
            ),
            BackupInfoCard(
              title: t.backup_controller_page_remainder,
              subtitle: t.immich2_download_remaining,
              info: plan.missing.length.toString(),
              isLoading: state.busy,
              onTap: plan.missing.isEmpty ? null : _details,
            ),
          ],
          const Divider(),
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: context.primaryColor.withValues(alpha: 0.4), width: 1.5),
            ),
            color: context.colorScheme.surfaceContainerLow,
            child: SwitchListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              secondary: CircleAvatar(
                backgroundColor: context.primaryColor.withValues(alpha: 0.15),
                child: const ServerDownloadIcon(),
              ),
              title: Text(
                t.immich2_auto_download,
                style: context.textTheme.titleMedium?.copyWith(color: context.primaryColor),
              ),
              value: state.enabled,
              onChanged: state.enabled || canEnable
                  ? (value) => ref.read(albumSyncProvider.notifier).setEnabled(value)
                  : null,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              t.immich2_server_to_phone_description,
              textAlign: TextAlign.center,
              style: context.textTheme.bodySmall?.copyWith(color: context.colorScheme.onSurfaceSecondary),
            ),
          ),
          if (names.isNotEmpty) BackupFooter(downloading: state.enabled),
          TextButton.icon(
            icon: const Icon(Icons.manage_search_rounded),
            onPressed: state.busy ? null : _manual,
            label: Text(t.immich2_manual_download),
          ),
        ],
      ),
    );
  }
}
