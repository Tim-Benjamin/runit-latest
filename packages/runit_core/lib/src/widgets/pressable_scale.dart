import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../motion/motion.dart';

/// Wraps any tappable widget so it squishes slightly under the finger and
/// gives a light haptic tick — the physical "press" feel used across RunIt.
///
/// It only adds feedback; the child keeps handling its own taps.
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.pressedScale = 0.96,
    this.haptics = true,
  });

  final Widget child;
  final double pressedScale;
  final bool haptics;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _set(bool pressed) {
    if (_pressed == pressed) return;
    setState(() => _pressed = pressed);
    if (pressed && widget.haptics) HapticFeedback.lightImpact();
  }

  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed && !motion.isOff ? widget.pressedScale : 1,
        duration: motion.essential(MotionTokens.quick),
        curve: MotionTokens.standardCurve,
        child: widget.child,
      ),
    );
  }
}
