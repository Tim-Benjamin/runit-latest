import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../theme/runit_tokens.dart';
import '../widgets/campus_route_animation.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/pressable_scale.dart';

/// Settings → Animations. Changes apply instantly across the whole app,
/// and the preview at the top shows the effect live.
class MotionSettingsScreen extends ConsumerWidget {
  const MotionSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(motionPreferenceProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Animations')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.gutter,
          Space.sm,
          Space.gutter,
          Space.xxxl,
        ),
        children: [
          // Preview. Keyed on the level so it restarts when you switch.
          ClipRRect(
            borderRadius: Corners.card,
            child: Container(
              height: 190,
              color: RunitColors.cyprus,
              child: CampusRouteAnimation(
                key: ValueKey(Motion.of(context).level),
                onDark: true,
              ),
            ),
          ),
          const SizedBox(height: Space.lg),
          Text(
            'Choose how much RunIt moves. You can change this any time.',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: Space.lg),
          for (final (i, option) in MotionPreference.values.indexed) ...[
            FadeSlideIn(
              delay: MotionTokens.stagger * i,
              child: _OptionCard(
                option: option,
                selected: option == selected,
                onTap: () =>
                    ref.read(motionPreferenceProvider.notifier).select(option),
              ),
            ),
            const SizedBox(height: Space.md),
          ],
        ],
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final MotionPreference option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final motion = Motion.of(context);
    final duration = motion.essential(MotionTokens.standard);
    final accent = scheme.primary;

    return PressableScale(
      pressedScale: 0.98,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: Corners.card,
          child: AnimatedContainer(
            duration: duration,
            curve: MotionTokens.standardCurve,
            padding: const EdgeInsets.all(Space.lg),
            decoration: BoxDecoration(
              borderRadius: Corners.card,
              color: selected
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerLow,
              border: Border.all(
                color: selected ? accent : scheme.outlineVariant,
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Radio indicator.
                AnimatedContainer(
                  duration: duration,
                  curve: MotionTokens.standardCurve,
                  margin: const EdgeInsets.only(top: 2),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? accent : scheme.outline,
                      width: selected ? 7 : 2,
                    ),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(option.label, style: text.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        option.description,
                        style: text.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
