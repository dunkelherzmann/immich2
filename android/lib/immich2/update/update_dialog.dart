// Immich²: Check for updates (SPECIFICATION.md, "Updating itself"): the Settings row, the check at start and its
// dialogs, in the words and steps of Herb's Download Manager's Software Update, drawn as Immich's own dialogs
// (ConfirmDialog's shape and buttons).
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/update/release.dart';
import 'package:immich_mobile/immich2/update/update.service.dart';
import 'package:immich_mobile/utils/bytes_units.dart';
import 'package:immich_ui/immich_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher_string.dart';

const _shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10)));

/// The app's own version, for the Settings row and the dialogs.
final immich2OwnVersionProvider = FutureProvider<String>((ref) async => (await PackageInfo.fromPlatform()).version);

/// The last row of Settings: "Check for updates", with the app's version under it.
class Immich2UpdateCard extends ConsumerWidget {
  /// The tablet layout's plain row instead of a card.
  final bool asListTile;

  const Immich2UpdateCard({super.key, this.asListTile = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(immich2OwnVersionProvider).valueOrNull ?? '';
    void onTap() => unawaited(immich2CheckForUpdates(context, ref, byHand: true));
    if (asListTile) {
      return ListTile(
        title: Text(context.t.immich2_check_for_updates),
        subtitle: Text(context.t.immich2_update_current(version: version)),
        leading: const Icon(Icons.system_update_outlined),
        onTap: onTap,
      );
    }
    return SettingsCard(
      icon: Icons.system_update_outlined,
      title: context.t.immich2_check_for_updates,
      subtitle: context.t.immich2_update_current(version: version),
      onTap: onTap,
    );
  }
}

/// Checks GitHub for a newer release and offers it. At start ([byHand] false) only a release build checks, at most
/// once a day, saying nothing unless it finds a version that wasn't skipped; by hand it always says what it found.
Future<void> immich2CheckForUpdates(BuildContext context, WidgetRef ref, {required bool byHand}) async {
  final service = ref.read(immich2UpdateServiceProvider);
  final now = DateTime.now();
  if (!byHand && (!kReleaseMode || !Platform.isAndroid || !await service.due(now))) {
    return;
  }

  Immich2Found? found;
  Immich2CheckFailed? failed;
  Future<void> run() async {
    try {
      found = await service.check(now);
    } on Immich2CheckFailed catch (e) {
      failed = e;
    } catch (_) {
      failed = const Immich2CheckFailed();
    }
  }

  final checking = run();
  if (byHand && context.mounted) {
    unawaited(_showChecking(context, checking));
  }
  await checking;
  if (!context.mounted) {
    return;
  }

  final own = await ref.read(immich2OwnVersionProvider.future);
  if (!context.mounted) {
    return;
  }
  switch ((found, failed)) {
    case (_, final f?):
      if (byHand) {
        final status = f.status;
        await _alert(
          context,
          title: context.t.immich2_update_cant_check,
          body: status == null ? context.t.immich2_update_no_answer : context.t.immich2_update_refused(status: status),
        );
      }
    case (Immich2Newer(:final release, :final skipped), _):
      if (byHand || !skipped) {
        await _offer(context, ref, release, own);
      }
    case _:
      if (byHand) {
        await _alert(
          context,
          title: context.t.immich2_update_newest(version: own),
          body: context.t.immich2_update_checked_now,
        );
      }
  }
}

Future<void> _showChecking(BuildContext context, Future<void> checking) {
  final navigator = Navigator.of(context, rootNavigator: true);
  var open = true;
  unawaited(checking.whenComplete(() => open ? navigator.pop() : null));
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        shape: _shape,
        content: Row(
          children: [
            const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(width: 20),
            Expanded(child: Text(context.t.immich2_update_checking)),
          ],
        ),
      ),
    ),
  ).whenComplete(() => open = false);
}

enum _Choice { skip, later, update }

Future<void> _offer(BuildContext context, WidgetRef ref, Immich2Release release, String own) async {
  final service = ref.read(immich2UpdateServiceProvider);
  final choice = await showDialog<_Choice>(
    context: context,
    useRootNavigator: true,
    builder: (context) => _OfferDialog(release: release, own: own),
  );
  if (!context.mounted) {
    return;
  }
  switch (choice) {
    case _Choice.skip:
      await service.skip(release);
    case _Choice.update:
      await _update(context, service, release);
    case _Choice.later || null:
      break;
  }
}

class _OfferDialog extends StatelessWidget {
  final Immich2Release release;
  final String own;

  const _OfferDialog({required this.release, required this.own});

  @override
  Widget build(BuildContext context) {
    final notes = release.noteLines;
    final button = TextStyle(color: context.primaryColor, fontWeight: FontWeight.bold);
    return AlertDialog(
      shape: _shape,
      title: Text(context.t.immich2_update_available(version: release.version)),
      content: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: context.height * 0.5),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(context.t.immich2_update_you_have(version: own)),
              const SizedBox(height: 16),
              Text(
                context.t.whats_new.toUpperCase(),
                style: context.textTheme.labelMedium?.copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              if (notes.isEmpty)
                Text(context.t.immich2_update_no_notes, style: context.textTheme.bodyMedium)
              else
                for (final line in notes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(line, style: context.textTheme.bodyMedium),
                  ),
            ],
          ),
        ),
      ),
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(_Choice.skip),
          child: Text(context.t.immich2_update_skip, style: button),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_Choice.later),
          child: Text(context.t.immich2_update_later, style: button),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_Choice.update),
          child: Text(context.t.action_common_update),
        ),
      ],
    );
  }
}

Future<void> _update(BuildContext context, Immich2UpdateService service, Immich2Release release) async {
  final outcome = await showDialog<Object?>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (context) => _DownloadDialog(service: service, release: release),
  );
  if (!context.mounted) {
    return;
  }
  switch (outcome) {
    case final File file:
      final failure = await service.install(file);
      if (failure != null && failure.isNotEmpty && context.mounted) {
        await _alert(
          context,
          title: context.t.immich2_update_not_installed,
          body: context.t.immich2_update_unchanged(error: _sentence(failure)),
        );
      }
    case Immich2Refused(:final refusal):
      await _alert(
        context,
        title: context.t.immich2_update_not_checked,
        body: switch (refusal) {
          Immich2Mismatch() => context.t.immich2_update_mismatch,
          Immich2WrongPackage(:final package) => context.t.immich2_update_wrong_package(
            package: package.isEmpty ? '?' : package,
          ),
          Immich2WrongSigner() => context.t.immich2_update_wrong_signer,
        },
        page: service.trustedPage(release),
      );
    case Immich2NoApk():
      await _alert(
        context,
        title: context.t.immich2_update_not_checked,
        body: context.t.immich2_update_no_file,
        page: service.trustedPage(release),
      );
    case Immich2DownloadFailed(:final reason):
      await _alert(
        context,
        title: context.t.immich2_update_not_downloaded,
        body: context.t.immich2_update_unchanged(error: _sentence(reason)),
        page: service.trustedPage(release),
      );
    case final Object error:
      await _alert(
        context,
        title: context.t.immich2_update_not_downloaded,
        body: context.t.immich2_update_unchanged(error: _sentence('$error')),
        page: service.trustedPage(release),
      );
    case null:
      break; // cancelled
  }
}

String _sentence(String s) {
  final t = s.trim();
  return t.endsWith('.') ? t.substring(0, t.length - 1) : t;
}

/// Downloads and checks the APK, then closes with the checked file, the reason it failed, or null when cancelled.
class _DownloadDialog extends StatefulWidget {
  final Immich2UpdateService service;
  final Immich2Release release;

  const _DownloadDialog({required this.service, required this.release});

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  final _cancel = Immich2Cancel();
  int _done = 0;
  int _total = 0;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    Object? outcome;
    try {
      outcome = await widget.service.download(
        widget.release,
        cancel: _cancel,
        onProgress: (done, total) {
          if (mounted) {
            setState(() {
              _done = done;
              _total = total;
            });
          }
        },
        onChecking: () {
          if (mounted) {
            setState(() => _checking = true);
          }
        },
      );
    } catch (e) {
      outcome = e;
    }
    if (mounted) {
      Navigator.of(context).pop(outcome);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fraction = _total > 0 && !_checking ? _done / _total : null;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        shape: _shape,
        title: Text(context.t.immich2_update_downloading(version: widget.release.version)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(value: fraction),
            const SizedBox(height: 10),
            Text(
              _checking
                  ? context.t.immich2_update_verifying
                  : _total > 0
                  ? context.t.immich2_update_size_of(done: formatBytes(_done), all: formatBytes(_total))
                  : context.t.downloading,
              style: context.textTheme.bodyMedium,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _checking ? null : _cancel.cancel,
            child: Text(
              context.t.cancel,
              style: TextStyle(color: context.primaryColor, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _alert(BuildContext context, {required String title, required String body, String? page}) =>
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (context) {
        final button = TextStyle(color: context.primaryColor, fontWeight: FontWeight.bold);
        return AlertDialog(
          shape: _shape,
          title: Text(title),
          content: Text(body),
          actions: [
            if (page != null && page.isNotEmpty)
              TextButton(
                onPressed: () => unawaited(launchUrlString(page, mode: LaunchMode.externalApplication)),
                child: Text(context.t.immich2_update_show_page, style: button),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              // ConfirmDialog's OK: "OK", "Aceptar" (upstream's plain `ok` is "Ok", and "Sí" in Spanish).
              child: Text(context.t.backup_controller_page_background_battery_info_ok, style: button),
            ),
          ],
        );
      },
    );
