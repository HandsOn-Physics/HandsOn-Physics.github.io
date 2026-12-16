import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';
import '../../services/network/local_tracker.dart';
import '../../state/server_consent.dart';

/// Covers the app with the question "Send video to this server?" whenever
/// something wants camera video to leave the device. It sits above the
/// router, so it works on any screen.
class ServerConsentGate extends ConsumerWidget {
  const ServerConsentGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = ref.watch(serverConsentProvider.select((s) => s.pending));
    return Stack(
      children: [
        child,
        if (request != null)
          Positioned.fill(child: _ConsentCard(request: request)),
      ],
    );
  }
}

class _ConsentCard extends ConsumerWidget {
  const _ConsentCard({required this.request});

  final ConsentRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final consent = ref.read(serverConsentProvider.notifier);
    // Whether saying no still leaves tracking that works on this device.
    final canStay = switch (request.reason) {
      ConsentReason.tooSlow => true,
      ConsentReason.couldNotStart || ConsentReason.unsupportedBrowser => false,
      ConsentReason.classroomLink ||
      ConsentReason.other => LocalTracker.supported,
    };
    final server = request.reason == ConsentReason.other
        ? 'Only send video to a server you trust.'
        : 'The server uses each frame to track the object and does not '
              'save it.';
    final ifNo = canStay
        ? 'If you say no, tracking stays on this device and your video '
              'never leaves it.'
        : 'If you say no, nothing is sent and there are no measurements.';
    return Material(
      color: AppColors.scrim,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Material(
                color: scheme.surface,
                borderRadius: AppRadii.panelAll,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.xl),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(AppIcons.camera, color: scheme.onSurface),
                            const SizedBox(width: AppSpace.sm),
                            Expanded(
                              child: Text(
                                request.title,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.md),
                        Text(request.question, style: AppType.bodyStrong),
                        if (request.detail case final detail?) ...[
                          const SizedBox(height: AppSpace.sm),
                          Text(
                            detail,
                            style: AppType.body.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpace.sm),
                        Text(
                          '$server $ifNo',
                          style: AppType.body.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpace.xl),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: AppSpace.sm,
                          runSpacing: AppSpace.sm,
                          children: [
                            TextButton(
                              onPressed: () => consent.answer(false),
                              child: Text(
                                canStay
                                    ? 'Keep video on this device'
                                    : "Don't send video",
                              ),
                            ),
                            FilledButton(
                              onPressed: () => consent.answer(true),
                              child: const Text('Send video'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
