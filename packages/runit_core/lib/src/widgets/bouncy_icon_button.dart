import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../motion/motion.dart';

/// Round icon button with a jelly feel: squashes wide and flat under the
/// finger, then wobbles back through a stretch. With [spin], the icon also
/// does an elastic quarter-turn on every tap (nice for settings and refresh).
class BouncyIconButton extends StatefulWidget {
  const BouncyIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.background,
    this.size = 46,
    this.spin = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;
  final Color? background;
  final double size;
  final bool spin;

  @override
  State<BouncyIconButton> createState() => _BouncyIconButtonState();
}

class _BouncyIconButtonState extends State<BouncyIconButton>
    with TickerProviderStateMixin {
  /// 0 = rest, 1 = fully squashed. Overshoots below 0 on release (= stretch).
  late final AnimationController _squash =
      AnimationController.unbounded(vsync: this);

  /// Rotation in turns.
  late final AnimationController _turns =
      AnimationController.unbounded(vsync: this);

  @override
  void dispose() {
    _squash.dispose();
    _turns.dispose();
    super.dispose();
  }

  void _spring(double target, SpringDescription spring) {
    if (Motion.of(context).isOff) {
      _squash.value = 0;
      return;
    }
    _squash.animateWith(
      SpringSimulation(spring, _squash.value, target, _squash.velocity),
    );
  }

  void _tap() {
    final onPressed = widget.onPressed;
    if (onPressed == null) return;
    final motion = Motion.of(context);
    if (widget.spin && motion.decorative) {
      _turns.animateTo(
        _turns.value.roundToDouble() + 0.25,
        duration: const Duration(milliseconds: 750),
        curve: Curves.elasticOut,
      );
    }
    onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.onSurface;
    final enabled = widget.onPressed != null;

    Widget button = Listener(
      onPointerDown: (_) {
        if (!enabled) return;
        HapticFeedback.selectionClick();
        _spring(1, MotionTokens.pressSpring);
      },
      onPointerUp: (_) => _spring(0, MotionTokens.releaseSpring),
      onPointerCancel: (_) => _spring(0, MotionTokens.releaseSpring),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _tap : null,
        child: AnimatedBuilder(
          animation: Listenable.merge([_squash, _turns]),
          builder: (context, child) {
            final p = _squash.value;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.diagonal3Values(1 + 0.14 * p, 1 - 0.16 * p, 1),
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: widget.background,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Transform.rotate(
                    angle: _turns.value * 2 * 3.141592653589793,
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: Icon(
            widget.icon,
            color: enabled ? color : color.withValues(alpha: 0.4),
          ),
        ),
      ),
    );

    button = Semantics(
      button: true,
      enabled: enabled,
      label: widget.tooltip,
      onTap: enabled ? _tap : null,
      child: button,
    );

    final tooltip = widget.tooltip;
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}
