import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/morph_route.dart';
import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../theme/runit_tokens.dart';
import '../widgets/backend_status_chip.dart';
import '../widgets/bouncy_icon_button.dart';
import '../widgets/campus_route_animation.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/live_dot.dart';
import '../widgets/runit_button.dart';
import '../widgets/runit_wordmark.dart';

/// First screen for signed-out people. Each app supplies its own copy.
///
/// Layout: Cyprus top half with the live route illustration, Sand sheet
/// below with the pitch and actions, revealed in a staggered sequence.
class RunitWelcomeScreen extends StatelessWidget {
  const RunitWelcomeScreen({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
    this.wordmarkSuffix,
    this.onOpenSettings,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final String primaryLabel;
  /// Receives the button's position so the next screen can morph out of it.
  final ValueChanged<MorphOrigin?> onPrimary;
  final String secondaryLabel;
  final ValueChanged<MorphOrigin?> onSecondary;
  final String? wordmarkSuffix;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;
    final top = isDark ? RunitColors.cyprusDeep : RunitColors.cyprus;
    const step = MotionTokens.stagger;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        systemNavigationBarColor: scheme.surface,
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: top,
        body: Column(
          children: [
            // ── Illustration ──
            Expanded(
              child: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.gutter,
                        Space.md,
                        Space.sm,
                        0,
                      ),
                      child: Row(
                        children: [
                          FadeSlideIn(
                            offset: const Offset(0, -12),
                            child: RunitWordmark(
                              size: 28,
                              color: RunitColors.sand,
                              suffix: wordmarkSuffix,
                            ),
                          ),
                          const Spacer(),
                          if (onOpenSettings != null)
                            BouncyIconButton(
                              tooltip: 'Animation settings',
                              onPressed: onOpenSettings,
                              color: RunitColors.sand,
                              icon: Icons.tune_rounded,
                              spin: true,
                            ),
                        ],
                      ),
                    ),
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.all(Space.lg),
                        child: CampusRouteAnimation(onDark: true),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Pitch + actions ──
            FadeSlideIn(
              offset: const Offset(0, 80),
              duration: MotionTokens.emphasized,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: Corners.sheet,
                ),
                padding: EdgeInsets.fromLTRB(
                  Space.xl,
                  Space.xl,
                  Space.xl,
                  Space.lg + MediaQuery.paddingOf(context).bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FadeSlideIn(
                      delay: step * 3,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: Corners.pill,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const LiveDot(size: 7),
                            Text(
                              eyebrow,
                              style: text.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                    FadeSlideIn(
                      delay: step * 4,
                      child: Text(title, style: text.displaySmall),
                    ),
                    const SizedBox(height: Space.md),
                    FadeSlideIn(
                      delay: step * 5,
                      child: Text(
                        subtitle,
                        style: text.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.xl),
                    FadeSlideIn(
                      delay: step * 6,
                      child: RunitButton(
                        label: primaryLabel,
                        onMorph: onPrimary,
                      ),
                    ),
                    const SizedBox(height: Space.sm),
                    FadeSlideIn(
                      delay: step * 7,
                      child: RunitButton(
                        label: secondaryLabel,
                        variant: RunitButtonVariant.ghost,
                        onMorph: onSecondary,
                      ),
                    ),
                    const Center(child: BackendStatusChip()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
