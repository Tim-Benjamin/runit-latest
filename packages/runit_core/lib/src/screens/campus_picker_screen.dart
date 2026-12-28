import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/friendly_error.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../theme/runit_tokens.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/live_dot.dart';
import '../widgets/runit_button.dart';
import '../widgets/state_views.dart';

/// "Which campus are you on?" Live campuses can be picked; coming-soon ones
/// offer the waitlist.
class CampusPickerScreen extends ConsumerWidget {
  const CampusPickerScreen({
    super.key,
    required this.onPicked,
    this.title = 'Where are you\nstudying?',
    this.subtitle = 'We’ll show you shops and runners on your campus.',
    this.onSignOut,
  });

  final Future<void> Function(Campus campus) onPicked;
  final String title;
  final String subtitle;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final campuses = ref.watch(campusesProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return campuses.when(
      loading: () => const RunitLoadingView(message: 'Finding campuses…'),
      error: (e, _) => RunitErrorView(
        error: e,
        onRetry: () => ref.invalidate(campusesProvider),
      ),
      data: (list) => Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xl, Space.gutter, Space.xxl),
            children: [
              FadeSlideIn(child: Text(title, style: text.displaySmall)),
              const SizedBox(height: Space.sm),
              FadeSlideIn(
                delay: MotionTokens.stagger,
                child: Text(
                  subtitle,
                  style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: Space.xl),
              for (final (i, campus) in list.indexed) ...[
                FadeSlideIn(
                  delay: MotionTokens.stagger * (i + 2),
                  child: _CampusCard(
                    campus: campus,
                    onPick: () => onPicked(campus),
                    onWaitlist: () async {
                      final uid = ref.read(currentUserIdProvider);
                      if (uid == null) return;
                      try {
                        await ref.read(runitRepositoryProvider).joinWaitlist(uid, campus.id);
                        if (context.mounted) {
                          _snack(context, "You're on the list. We'll tell you when ${campus.code} goes live.");
                        }
                      } catch (e) {
                        if (context.mounted) _snack(context, friendlyError(e));
                        rethrow;
                      }
                    },
                  ),
                ),
                const SizedBox(height: Space.md),
              ],
              if (onSignOut != null) ...[
                const SizedBox(height: Space.lg),
                RunitButton(
                  label: 'Sign out',
                  variant: RunitButtonVariant.ghost,
                  onPressed: onSignOut,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static void _snack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
}

class _CampusCard extends StatelessWidget {
  const _CampusCard({
    required this.campus,
    required this.onPick,
    required this.onWaitlist,
  });

  final Campus campus;
  final Future<void> Function() onPick;
  final Future<void> Function() onWaitlist;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final live = campus.isLive;

    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: Corners.card,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: live ? RunitColors.cyprus : scheme.surfaceContainerHigh,
                  borderRadius: const BorderRadius.all(Corners.md),
                ),
                child: Text(
                  campus.code,
                  style: text.labelLarge?.copyWith(
                    color: live ? RunitColors.sand : scheme.onSurfaceVariant,
                    fontSize: campus.code.length > 4 ? 11 : 14,
                  ),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(campus.name, style: text.titleMedium),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (live)
                          const LiveDot(size: 6)
                        else
                          const Icon(Icons.schedule_rounded, size: 14, color: RunitColors.amber),
                        const SizedBox(width: 2),
                        Text(
                          live ? 'Live in ${campus.city}' : 'Coming soon · ${campus.city}',
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          if (live)
            RunitButton(label: 'This is my campus', onPressed: onPick, height: 52)
          else
            RunitButton(
              label: 'Notify me when it opens',
              variant: RunitButtonVariant.secondary,
              onPressed: onWaitlist,
              height: 52,
            ),
        ],
      ),
    );
  }
}
