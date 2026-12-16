// Immich²: Server → phone, the Settings sub-page (SPECIFICATION.md §3.2, design/layout.md, mockup frames 3–5, 11–14).
// Laid out like upstream's Free Up Space page (widgets/settings/free_up_space_settings.dart): its intro box, its
// Stepper and step styles, its Scan button and spinner, its orange box and its Preview button.
import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/entities/store.entity.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/server_to_phone/server_to_phone.provider.dart';
import 'package:immich_mobile/providers/haptic_feedback.provider.dart';
import 'package:immich_mobile/routing/router.dart';
import 'package:immich_mobile/utils/bytes_units.dart';
import 'package:immich_mobile/widgets/common/immich_toast.dart';
import 'package:intl/intl.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class ServerToPhoneSettings extends ConsumerStatefulWidget {
  const ServerToPhoneSettings({super.key});

  @override
  ConsumerState<ServerToPhoneSettings> createState() => _ServerToPhoneSettingsState();
}

class _ServerToPhoneSettingsState extends ConsumerState<ServerToPhoneSettings> {
  static const _scanStep = 0;
  static const _downloadStep = 1;

  int? _currentStep;

  @override
  void initState() {
    super.initState();
    unawaited(WakelockPlus.enable());
  }

  @override
  void dispose() {
    super.dispose();
    unawaited(WakelockPlus.disable());
  }

  bool _hasDownloadStep(ServerToPhoneState state) =>
      state.showsResult && !state.isScanning && state.missing!.isNotEmpty && !state.needsFullAccess;

  Future<void> _scan() async {
    ref.read(hapticFeedbackProvider.notifier).mediumImpact();
    setState(() => _currentStep = _scanStep);
    final outcome = await ref.read(immich2ServerToPhoneProvider.notifier).scan();
    if (!mounted) {
      return;
    }
    switch (outcome) {
      case ScanOutcome.serverUnreachable:
        ImmichToast.show(
          context: context,
          msg: context.t.immich2_server_unreachable(address: _serverAddress()),
          toastType: ToastType.error,
        );
      case ScanOutcome.failed:
        ImmichToast.show(context: context, msg: context.t.scaffold_body_error_occurred, toastType: ToastType.error);
      case ScanOutcome.done:
      case ScanOutcome.cancelled:
      case ScanOutcome.noFullAccess:
        setState(() => _currentStep = null);
        return;
    }
    // The Scan step stays open with Retry, also over an earlier result (spec §3.7).
    setState(() => _currentStep = _scanStep);
  }

  String _serverAddress() {
    final endpoint = Store.tryGet(StoreKey.serverEndpoint);
    if (endpoint == null) {
      return '';
    }
    final uri = Uri.tryParse(endpoint);
    if (uri == null || uri.host.isEmpty) {
      return endpoint;
    }
    // Plain wording: the host, and the port only when the address names one ("photos.example.com", "10.0.2.2:2284").
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }

  void _showPreview() {
    ref.read(hapticFeedbackProvider.notifier).mediumImpact();
    unawaited(context.pushRoute(const ServerToPhonePreviewRoute()));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(immich2ServerToPhoneProvider);
    final notifier = ref.read(immich2ServerToPhoneProvider.notifier);
    // After a failed scan the saved result is hidden, the Scan step shows Retry (mockup frame 14).
    final hasResult = state.showsResult && !state.isScanning;
    final missingCount = state.missing?.length ?? 0;
    final hasDownloadStep = _hasDownloadStep(state);
    final currentStep = _currentStep ?? (hasDownloadStep ? _downloadStep : _scanStep);
    final subtitleStyle = context.textTheme.bodyMedium!.copyWith(
      color: context.textTheme.bodyMedium!.color!.withAlpha(215),
    );
    final numbers = NumberFormat.decimalPattern();

    StepStyle styleForState(StepState stepState) {
      switch (stepState) {
        case StepState.complete:
          return StepStyle(
            color: context.colorScheme.primary,
            indexStyle: TextStyle(color: context.colorScheme.onPrimary, fontWeight: FontWeight.w500),
          );
        case StepState.disabled:
          return StepStyle(
            color: context.colorScheme.onSurface.withValues(alpha: 0.38),
            indexStyle: TextStyle(color: context.colorScheme.surface, fontWeight: FontWeight.w500),
          );
        case StepState.indexed:
        case StepState.editing:
        case StepState.error:
          return StepStyle(
            color: context.colorScheme.onSurface.withValues(alpha: 0.6),
            indexStyle: TextStyle(color: context.colorScheme.surface, fontWeight: FontWeight.w500),
          );
      }
    }

    final scanState = hasDownloadStep ? StepState.complete : StepState.indexed;
    final downloadState = hasDownloadStep ? StepState.indexed : StepState.disabled;

    TextStyle? titleStyle(StepState stepState) => context.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
      color: switch (stepState) {
        StepState.complete => context.colorScheme.primary,
        StepState.disabled => context.colorScheme.onSurface.withValues(alpha: 0.38),
        _ => context.colorScheme.onSurface,
      },
    );

    Widget? scanSubtitle() {
      if (state.isScanning) {
        return Text(
          context.t.scanning,
          style: context.textTheme.bodyMedium?.copyWith(
            color: context.colorScheme.onSurface.withValues(alpha: 0.6),
            fontWeight: FontWeight.w500,
          ),
        );
      }
      if (!hasResult || state.needsFullAccess) {
        return null;
      }
      return Text(
        state.totalBytes > 0
            ? context.t.immich2_found_assets_with_size(count: missingCount, space: formatBytes(state.totalBytes))
            : context.t.immich2_found_assets(count: missingCount),
        style: context.textTheme.bodyMedium?.copyWith(
          color: missingCount > 0 ? context.colorScheme.primary : context.colorScheme.onSurface.withValues(alpha: 0.6),
          fontWeight: FontWeight.w500,
        ),
      );
    }

    String progressLine() => switch (state.phase) {
      ScanPhase.syncing || ScanPhase.idle => context.t.immich2_scan_syncing,
      ScanPhase.readingGallery => context.t.immich2_scan_reading_gallery,
      ScanPhase.fingerprinting => context.t.immich2_scan_fingerprinting(
        done: numbers.format(state.hashProcessed),
        all: numbers.format(state.hashTotal),
      ),
    };

    Widget scanControl() {
      if (state.isScanning) {
        return Column(
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                backgroundColor: context.colorScheme.primary.withAlpha(50),
              ),
            ),
            const SizedBox(height: 12),
            Text(progressLine(), style: subtitleStyle, textAlign: TextAlign.center),
            const SizedBox(height: 4),
            TextButton(onPressed: notifier.cancel, child: Text(context.t.cancel)),
          ],
        );
      }
      if (state.needsFullAccess) {
        return ElevatedButton(
          onPressed: notifier.grantPermission,
          style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
          child: Text(context.t.grant_permission),
        );
      }
      return ElevatedButton.icon(
        onPressed: state.loaded ? _scan : null,
        icon: Icon(state.lastScanFailed ? Icons.refresh : Icons.search),
        label: Text(
          state.lastScanFailed
              ? context.t.retry
              : hasResult
              ? context.t.rescan
              : context.t.scan,
        ),
        style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
      );
    }

    return SingleChildScrollView(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.colorScheme.surfaceContainerLow,
                borderRadius: const BorderRadius.all(Radius.circular(12)),
                border: Border.all(color: context.primaryColor.withValues(alpha: 0.25)),
              ),
              child: Text(context.t.immich2_server_to_phone_description, style: context.textTheme.bodyMedium),
            ),
          ),
          Stepper(
            physics: const NeverScrollableScrollPhysics(),
            currentStep: currentStep,
            onStepTapped: (step) {
              if (step == _scanStep || hasDownloadStep) {
                setState(() => _currentStep = step);
              }
            },
            controlsBuilder: (_, _) => const SizedBox.shrink(),
            steps: [
              Step(
                stepStyle: styleForState(scanState),
                title: Text(context.t.scan, style: titleStyle(scanState)),
                subtitle: scanSubtitle(),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The notes explain a scan before it runs; with a result (frame 11) the step shows only Rescan; after a failed
                    // scan (frame 14) they show again with Retry.
                    if (!hasResult || state.needsFullAccess)
                      for (final note in [
                        context.t.immich2_scan_note_first_scan,
                        context.t.immich2_scan_note_not_included,
                        context.t.immich2_scan_note_albums,
                        context.t.immich2_scan_note_missing_files,
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(note, style: subtitleStyle),
                        ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        context.t.include_archived,
                        style: context.textTheme.bodyLarge!.copyWith(fontWeight: FontWeight.w500, height: 1.5),
                      ),
                      value: state.includeArchived,
                      onChanged: state.isScanning ? null : (value) => unawaited(notifier.setIncludeArchived(value)),
                    ),
                    if (state.needsFullAccess) ...[
                      const SizedBox(height: 8),
                      _OrangeBox(text: context.t.immich2_limited_access),
                    ],
                    const SizedBox(height: 16),
                    Center(child: scanControl()),
                    if (hasResult && missingCount == 0 && !state.needsFullAccess) ...[
                      const SizedBox(height: 16),
                      _OrangeBox(text: context.t.no_assets_to_show),
                    ],
                  ],
                ),
                isActive: true,
                state: scanState,
              ),
              Step(
                stepStyle: styleForState(downloadState),
                title: Text(context.t.download, style: titleStyle(downloadState)),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(context.t.immich2_download_step_description, style: subtitleStyle),
                    if (state.unreadable > 0) ...[
                      const SizedBox(height: 16),
                      _OrangeBox(text: context.t.immich2_unreadable_photos(count: state.unreadable)),
                    ],
                    if (state.unhashed > 0) ...[
                      const SizedBox(height: 16),
                      _OrangeBox(text: context.t.immich2_unhashed_photos(count: state.unhashed)),
                    ],
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _showPreview,
                      icon: const Icon(Icons.preview),
                      label: Text(context.t.preview),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
                    ),
                  ],
                ),
                isActive: hasDownloadStep,
                state: downloadState,
              ),
            ],
          ),
          const SizedBox(height: 60),
        ],
      ),
    );
  }
}

/// Free Up Space's orange box (its "no assets found" note).
class _OrangeBox extends StatelessWidget {
  final String text;

  const _OrangeBox({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.1),
        borderRadius: const BorderRadius.all(Radius.circular(8)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info, color: Colors.orange),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: context.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
