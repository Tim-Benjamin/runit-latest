import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

/// Account tab for runners: shared account screen + runner details.
class RunnerAccountScreen extends ConsumerWidget {
  const RunnerAccountScreen({super.key, required this.runner, required this.onOpenAnimations});

  final RunnerProfile runner;
  final VoidCallback onOpenAnimations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AccountScreen(
      roleLabel: 'Runner · ${runner.deliveryMethod.label}',
      onOpenAnimations: onOpenAnimations,
      onSignOut: () async {
        // Stop being rung before leaving.
        try {
          await ref.read(runitRepositoryProvider).setOnline(false);
        } catch (_) {}
        await RunitPush.unregister();
        await ref.read(authRepositoryProvider).signOut();
      },
      extraSections: [
        AccountSection(
          title: 'Runner details',
          children: [
            AccountTile(
              icon: Icons.star_outline_rounded,
              title: 'Your rating',
              value: runner.ratingsCount == 0
                  ? 'No ratings yet'
                  : ratingLabel(runner.rating, runner.ratingsCount),
            ),
            AccountTile(
              icon: runner.deliveryMethod.icon,
              title: 'Gets around by',
              value: runner.deliveryMethod.label,
            ),
            AccountTile(
              icon: Icons.phone_android_rounded,
              title: 'MoMo for commission',
              value: [runner.momoNumber, ?runner.momoName].join(' · '),
            ),
            if ((runner.studentId ?? '').isNotEmpty)
              AccountTile(icon: Icons.badge_outlined, title: 'Student ID', value: runner.studentId),
            const AccountTile(
              icon: Icons.support_agent_rounded,
              title: 'Need to change these?',
              value: 'Contact your campus admin — they keep runner details verified.',
            ),
          ],
        ),
      ],
    );
  }
}
