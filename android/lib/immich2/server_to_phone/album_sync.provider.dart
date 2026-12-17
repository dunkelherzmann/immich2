import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/enums.dart';
import 'package:immich_mobile/extensions/network_capability_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_batch.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_plan.dart';
import 'package:immich_mobile/immich2/server_to_phone/download.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/hash_all.service.dart';
import 'package:immich_mobile/immich2/server_to_phone/missing_assets.repository.dart';
import 'package:immich_mobile/immich2/server_to_phone/settings.dart';
import 'package:immich_mobile/infrastructure/repositories/settings.repository.dart';
import 'package:immich_mobile/providers/background_sync.provider.dart';
import 'package:immich_mobile/providers/gallery_permission.provider.dart';
import 'package:immich_mobile/providers/infrastructure/platform.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/utils/bytes_units.dart';
import 'package:logging/logging.dart';

final albumSyncProvider = StateNotifierProvider<AlbumSync, AlbumSyncState>((ref) {
  return AlbumSync(ref, ref.watch(currentUserProvider.select((u) => u?.id)));
});

class AlbumSyncState {
  final Set<String> selected;
  final bool enabled;
  final bool busy;
  final String? error;
  final AlbumPlan? plan;

  final List<ServerAlbum>? albums;
  const AlbumSyncState({
    this.selected = const {},
    this.enabled = false,
    this.busy = false,
    this.error,
    this.plan,
    this.albums,
  });

  // Keep the picker available offline. Counts belong only to the selection that produced them.
  AlbumSyncState withChoice(Set<String> ids, bool enabled, {required bool busy}) => AlbumSyncState(
    selected: Set.unmodifiable(ids),
    enabled: enabled,
    busy: busy,
    albums: albums,
    plan: setEquals(ids, selected) ? plan : null,
  );

  AlbumSyncState progress({required bool busy, AlbumPlan? plan, String? error}) => AlbumSyncState(
    selected: selected,
    enabled: enabled,
    busy: busy,
    albums: plan?.albums ?? albums,
    plan: plan ?? this.plan,
    error: error,
  );
}

/// One run per account. Android's worker lock separates background and foreground engines.
class AlbumSync extends StateNotifier<AlbumSyncState> {
  AlbumSync(this._ref, this._user) : super(const AlbumSyncState());

  final Ref _ref;
  final String? _user;
  Completer<void>? _active;
  AlbumPass? _pass;
  @override
  void dispose() {
    _pass?.stop();
    super.dispose();
  }

  bool get _running => _active != null;
  final _log = Logger('AlbumSync');
  Immich2ServerToPhoneSettings get _settings => _ref.read(immich2ServerToPhoneSettingsProvider);

  Future<void> setSelected(Set<String> ids) => _change(ids, state.enabled && ids.isNotEmpty);
  Future<void> setEnabled(bool value) => _change(state.selected, value && state.selected.isNotEmpty);

  Future<void> _change(Set<String> ids, bool enabled) async {
    if (_user == null) {
      return;
    }
    try {
      await _settings.saveAlbumChoice(_user, ids, enabled);
      if (!mounted) {
        return;
      }
      _pass?.stop();
      state = state.withChoice(ids, enabled, busy: _running);
      await refresh();
    } catch (e, s) {
      _log.warning('Could not save server album choices', e, s);
      if (mounted) {
        _show(error: StaticTranslations.instance.scaffold_body_error_occurred);
      }
    }
  }

  Future<void> refresh() async {
    // A disabled automatic check can still be reading preferences as the page opens.
    await _active?.future;
    if (mounted) {
      await _run(manual: true);
    }
  }

  /// Called after the normal remote sync, including on app resume and Android periodic work.
  /// Returns true if the worker should retry a transient failure.
  Future<bool> afterSync({Future<void>? cancellation}) => _run(manual: false, cancellation: cancellation);

  void _show({AlbumPlan? plan, String? error}) {
    state = state.progress(busy: _running, plan: plan, error: error);
  }

  Future<bool> _run({required bool manual, Future<void>? cancellation}) async {
    final user = _user;
    if (_running || user == null || !mounted) {
      return false;
    }
    _active = Completer<void>();
    final t = StaticTranslations.instance;
    final pass = _pass = AlbumPass();
    unawaited(cancellation?.then((_) => pass.stop()));
    bool stopped() => !mounted || pass.stopped;
    String? error;
    try {
      // Finish previously requested native transfers even if the switch is now off,
      // the selection was cleared or the dashboard cannot reach the server.
      // Leave completed files pending until full gallery access is available.
      final permissions = _ref.read(galleryPermissionNotifier.notifier);
      final canRecover = await permissions.getGalleryPermissionStatus() == DevicePermissionStatus.granted;
      if (stopped()) {
        return false;
      }
      if (canRecover) {
        final downloads = _ref.read(immich2DownloadServiceProvider);
        await downloads.ready;
        if (stopped()) {
          return false;
        }
        if (!manual && downloads.hasDeferredDownloads) {
          error = t.download_failed;
          return true;
        }
      }
      final choice = await _settings.albumChoice(user);
      if (stopped() || (!manual && !choice.enabled)) {
        return false;
      }
      state = state.withChoice(choice.selected, choice.enabled, busy: true);
      final repo = _ref.read(immich2MissingAssetsRepositoryProvider);
      if (manual && !await _ref.read(backgroundSyncProvider).syncRemote()) {
        error = t.login_form_server_error;
        return true;
      }
      if (stopped()) {
        return false;
      }
      if (await permissions.getGalleryPermissionStatus() != DevicePermissionStatus.granted) {
        error = t.immich2_limited_access;
        return false;
      }
      if (stopped()) {
        return false;
      }
      if (choice.selected.isNotEmpty) {
        if (cancellation == null) {
          await _ref.read(backgroundSyncProvider).syncLocal();
        }
        if (stopped()) {
          return false;
        }
        await _ref.read(immich2HashAllServiceProvider).hashAll().drain<void>();
        if (stopped()) {
          return false;
        }
        final unknown = await repo.countUnhashedLocal();
        if (unknown > 0) {
          error = t.immich2_unhashed_photos(count: unknown);
        }
      }
      if (stopped()) {
        return false;
      }
      var plan = await repo.getAlbumPlan(user, choice.selected);
      if (stopped()) {
        return false;
      }
      _show(plan: plan);
      if (error != null || !state.enabled || plan.missing.isEmpty) {
        return false;
      }
      // The upstream gallery refresh can swallow a native read error. Verify coverage
      // against MediaStore before trusting a negative checksum lookup.
      if (!await coversGallery(_ref)) {
        error = t.scaffold_body_error_occurred;
        return true;
      }
      if (stopped()) {
        return false;
      }
      final network = _ref.read(connectivityApiProvider);
      final downloader = _ref.read(immich2DownloadServiceProvider);
      await downloader.checkSpace(plan.missing);
      var retry = false;
      while (!stopped() && state.enabled && plan.missing.isNotEmpty) {
        final wifi = (await network.getCapabilities()).isUnmetered;
        final config = SettingsRepository.instance.appConfig.backup;
        final batch = pass.next(
          plan.missing,
          wifiPhotos: !wifi && !config.useCellularForPhotos,
          wifiVideos: !wifi && !config.useCellularForVideos,
        );
        if (batch.isEmpty) {
          break;
        }
        if (await permissions.getGalleryPermissionStatus() != DevicePermissionStatus.granted) {
          error = t.immich2_limited_access;
          break;
        }
        if (stopped() || !state.enabled) {
          break;
        }
        final result = await pass.waitFor(
          downloader.download(
            batch,
            wifiPhotos: !config.useCellularForPhotos,
            wifiVideos: !config.useCellularForVideos,
            automatic: true,
            stopped: stopped,
          ),
        );
        if (result == null) {
          final timedOut = !stopped();
          pass.stop();
          downloader.markInterrupted(batch);
          if (timedOut) {
            error = t.download_failed;
          }
          return timedOut;
        }
        if (stopped()) {
          return false;
        }
        // The download's local sync can also index files from other apps.
        // Fingerprint those before scheduling the next group.
        if (await repo.countUnhashedLocal() > 0) {
          if (stopped()) {
            return false;
          }
          await _ref.read(immich2HashAllServiceProvider).hashAll().drain<void>();
          final unknown = await repo.countUnhashedLocal();
          if (unknown > 0) {
            error = t.immich2_unhashed_photos(count: unknown);
            return false;
          }
        }
        if (stopped()) {
          return false;
        }
        if (!await coversGallery(_ref)) {
          error = t.scaffold_body_error_occurred;
          return true;
        }
        plan = await repo.getAlbumPlan(user, choice.selected);
        if (stopped()) {
          return false;
        }
        _show(plan: plan);
        final outcomes = result.statuses.values;
        if (outcomes.contains(Immich2DownloadStatus.cancelled)) {
          break;
        }
        if (outcomes.contains(Immich2DownloadStatus.savedMismatch)) {
          error = t.immich2_file_differs;
        }
        if (outcomes.contains(Immich2DownloadStatus.failed) || outcomes.contains(Immich2DownloadStatus.differs)) {
          error ??= t.download_failed;
          retry = true;
        }
      }
      return retry;
    } on Immich2NotEnoughSpaceException catch (e) {
      error = t.immich2_not_enough_space(needed: formatBytes(e.neededBytes), free: formatBytes(e.freeBytes));
      return false;
    } catch (e, s) {
      _log.warning('Could not sync server albums', e, s);
      error = t.download_failed;
      return true;
    } finally {
      _pass = null;
      _active!.complete();
      _active = null;
      if (mounted && (state.busy || error != null)) {
        _show(error: error);
      }
    }
  }
}
