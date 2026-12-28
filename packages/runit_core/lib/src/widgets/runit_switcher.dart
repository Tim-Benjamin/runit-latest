import 'package:flutter/widgets.dart';

import '../motion/motion.dart';

/// Cross-fades (with a slight zoom on Full motion) whenever [stateKey]
/// changes. Use it to switch between loading / data / error views.
class RunitSwitcher extends StatelessWidget {
  const RunitSwitcher({super.key, required this.stateKey, required this.child});

  final Object stateKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    return AnimatedSwitcher(
      duration: motion.essential(MotionTokens.emphasized),
      switchInCurve: MotionTokens.emphasizedCurve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) {
        final faded = FadeTransition(opacity: animation, child: child);
        if (!motion.isFull) return faded;
        return ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
          child: faded,
        );
      },
      child: KeyedSubtree(key: ValueKey(stateKey), child: child),
    );
  }
}
