import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/enums.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/utilities/media_match.dart';
import 'package:immich_mobile/immich2/utilities/media_scan.dart';
import 'package:immich_mobile/presentation/widgets/images/local_image_provider.dart';
import 'package:immich_mobile/presentation/widgets/images/remote_image_provider.dart';
import 'package:immich_mobile/providers/api.provider.dart';
import 'package:immich_mobile/providers/gallery_permission.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';

class ScanPage extends ConsumerStatefulWidget {
  const ScanPage({super.key});
  @override
  ConsumerState<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<ScanPage> {
  MediaScan? _job;
  bool _remote = false;
  int _done = 0;
  int _total = 0;
  int _failed = 0;
  int _page = 0;
  List<MediaPair>? _results;
  String? _error;

  void _reset() {
    _job?.cancel();
    _job = null;
    _done = _total = _failed = _page = 0;
    _error = null;
    _results = null;
  }

  @override
  void dispose() {
    _job?.cancel();
    super.dispose();
  }

  Future<void> _scan() async {
    final job = MediaScan(ref.read(driftProvider), ref.read(apiServiceProvider));
    setState(() {
      _reset();
      _job = job;
    });
    try {
      final permissions = ref.read(galleryPermissionNotifier.notifier);
      var status = await permissions.getGalleryPermissionStatus();
      if (!mounted || _job != job) {
        return;
      }
      if (status != DevicePermissionStatus.granted) {
        status = await permissions.requestGalleryPermission();
      }
      if (!mounted || _job != job) {
        return;
      }
      if (status != DevicePermissionStatus.granted) {
        _error = context.t.permission;
        return;
      }
      final pairs = await job.run(_remote, (done, total, failed) {
        if (mounted && _job == job) {
          setState(() {
            _done = done;
            _total = total;
            _failed = failed;
          });
        }
      });
      if (!mounted || _job != job) {
        return;
      }
      if (!job.valid) {
        throw StateError('Session changed');
      }
      _results = pairs;
    } catch (_) {
      if (mounted && _job == job) {
        _error = context.t.error;
      }
    } finally {
      if (mounted && _job == job) {
        setState(() => _job = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final busy = _job != null;
    final pairs = _results;
    return Scaffold(
      appBar: AppBar(title: Text(t.scan)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(t.on_this_device, style: Theme.of(context).textTheme.titleMedium),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.remote_assets),
              subtitle: Text(t.immich2_remote_scan),
              value: _remote,
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      _reset();
                      _remote = v;
                    }),
            ),
            const SizedBox(height: 8),
            if (busy) ...[
              LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
              Text('${t.scanning}  $_done / $_total'),
            ],
            if (_error != null) Text(_error!),
            if (_failed > 0) Text('${t.failed} · $_failed'),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                onPressed: busy ? () => setState(_reset) : _scan,
                child: Text(
                  busy
                      ? t.cancel
                      : _error != null || _failed > 0
                      ? t.retry
                      : t.scan,
                ),
              ),
            ),
            if (pairs != null) ...[
              const Divider(height: 24),
              if (pairs.isEmpty)
                Center(
                  child: Text(
                    _total == 0
                        ? t.no_assets_to_show
                        : _failed > 0
                        ? '${t.matches} · 0'
                        : t.no_duplicates_found,
                  ),
                )
              else
                _compare(pairs[_page], pairs.length),
            ],
          ],
        ),
      ),
    );
  }

  Widget _compare(MediaPair pair, int count) {
    final t = context.t;
    final label = switch (pair.evidence) {
      Evidence.identical => t.immich2_identical_files,
      Evidence.frames => t.immich2_similar_frames,
      Evidence.photo => t.immich2_similar_photos,
      Evidence.poster => t.immich2_similar_covers,
    };
    return Column(
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton(onPressed: _page > 0 ? () => setState(() => _page--) : null, child: Text(t.previous)),
            Text('${_page + 1} / $count'),
            TextButton(onPressed: _page + 1 < count ? () => setState(() => _page++) : null, child: Text(t.next)),
          ],
        ),
        Semantics(
          liveRegion: true,
          child: Text(label, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth < 320 || MediaQuery.textScalerOf(context).scale(14) > 22
                ? box.maxWidth
                : (box.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 16,
              children: [
                for (final item in [pair.left, pair.right])
                  SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        AspectRatio(
                          aspectRatio: 1.2,
                          child: Image(
                            image: item.remote
                                ? RemoteImageProvider.thumbnail(
                                    assetId: item.id,
                                    thumbhash: item.thumb ?? '',
                                    edited: false,
                                  )
                                : LocalThumbProvider(
                                    id: item.id,
                                    assetType: item.video ? AssetType.video : AssetType.image,
                                    checksum: item.checksum,
                                  ),
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(item.remote ? t.remote : t.local, style: Theme.of(context).textTheme.labelLarge),
                        Text(item.name, textAlign: TextAlign.center),
                        if (item.width != null && item.height != null)
                          Text('${item.width} × ${item.height}', style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
