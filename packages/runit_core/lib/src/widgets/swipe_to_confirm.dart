import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import 'particle_burst.dart';
import 'runit_button.dart' show ActionCancelled;

/// Drag the knob to the end to confirm: for actions you shouldn't trigger by
/// accident ("Delivered", "Picked up").
///
/// * the label shimmers to invite the swipe and fades as you drag;
/// * let go early → the knob springs back;
/// * reach the end → haptic, burst, spinner while [onConfirmed] runs,
///   then resets (or shakes back if it throws).
class SwipeToConfirm extends StatefulWidget {
  const SwipeToConfirm({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.icon = Icons.arrow_forward_rounded,
    this.color,
    this.enabled = true,
  });

  final String label;
  final Future<void> Function() onConfirmed;
  final IconData icon;
  final Color? color;
  final bool enabled;

  @override
  State<SwipeToConfirm> createState() => _SwipeToConfirmState();
}

class _SwipeToConfirmState extends State<SwipeToConfirm> with TickerProviderStateMixin {
  static const _height = 64.0;
  static const _pad = 5.0;
  late final AnimationController _pos = AnimationController.unbounded(vsync: this);
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  bool _busy = false;
  double _track = 1; // max knob travel in px

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context).decorative) {
      if (!_shimmer.isAnimating) _shimmer.repeat();
    } else {
      _shimmer.stop();
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    _shimmer.dispose();
    super.dispose();
  }

  void _springTo(double target, {double velocity = 0}) {
    if (Motion.of(context).isOff) {
      _pos.value = target;
      return;
    }
    _pos.animateWith(SpringSimulation(MotionTokens.releaseSpring, _pos.value, target, velocity));
  }

  Future<void> _complete() async {
    setState(() => _busy = true);
    HapticFeedback.heavyImpact().ignore();
    final box = context.findRenderObject();
    if (box is RenderBox) {
      ParticleBurst.show(context, box.localToGlobal(Offset(box.size.width - _height / 2, _height / 2)));
    }
    try {
      await widget.onConfirmed();
    } on ActionCancelled {
      // fall through to reset
    } catch (_) {
      HapticFeedback.vibrate().ignore();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _springTo(0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final color = widget.color ?? scheme.primary;
    final onColor = color.computeLuminance() > 0.5 ? RunitColors.cyprusInk : Colors.white;
    final enabled = widget.enabled && !_busy;

    return LayoutBuilder(
      builder: (context, constraints) {
        _track = (constraints.maxWidth - _height).clamp(1.0, double.infinity);
        return Opacity(
          opacity: widget.enabled ? 1 : 0.5,
          child: Container(
            height: _height,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(_height / 2),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: AnimatedBuilder(
              animation: Listenable.merge([_pos, _shimmer]),
              builder: (context, _) {
                final p = (_pos.value / _track).clamp(0.0, 1.0);
                return Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    // Fill that follows the knob.
                    Container(
                      width: _height + _pos.value.clamp(0.0, _track),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.25 + 0.6 * p),
                        borderRadius: BorderRadius.circular(_height / 2),
                      ),
                    ),
                    // Label with a moving shimmer.
                    Center(
                      child: Opacity(
                        opacity: (1 - p * 1.6).clamp(0.0, 1.0),
                        child: ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback: (rect) {
                            final s = _shimmer.value * 2 - 0.5;
                            return LinearGradient(
                              colors: [
                                scheme.onSurface.withValues(alpha: 0.55),
                                scheme.onSurface,
                                scheme.onSurface.withValues(alpha: 0.55),
                              ],
                              stops: [s - 0.2, s, s + 0.2].map((v) => v.clamp(0.0, 1.0)).toList(),
                            ).createShader(rect);
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: _height),
                            child: Text(
                              widget.label,
                              style: text.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // The knob.
                    Positioned(
                      left: _pos.value.clamp(0.0, _track),
                      child: GestureDetector(
                        onHorizontalDragStart: enabled ? (_) => HapticFeedback.selectionClick() : null,
                        onHorizontalDragUpdate: enabled
                            ? (d) => _pos.value = (_pos.value + d.delta.dx).clamp(0.0, _track)
                            : null,
                        onHorizontalDragEnd: enabled
                            ? (d) {
                                final v = d.primaryVelocity ?? 0;
                                if (_pos.value / _track > 0.82 || (v > 900 && _pos.value / _track > 0.5)) {
                                  _pos.value = _track;
                                  unawaited(_complete());
                                } else {
                                  _springTo(0, velocity: v);
                                }
                              }
                            : null,
                        child: Container(
                          width: _height - _pad * 2,
                          height: _height - _pad * 2,
                          margin: const EdgeInsets.all(_pad),
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: color.withValues(alpha: 0.4),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: _busy
                              ? Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: CircularProgressIndicator(strokeWidth: 2.5, color: onColor),
                                )
                              : Icon(p > 0.95 ? Icons.check_rounded : widget.icon, color: onColor),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
