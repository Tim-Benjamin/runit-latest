import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../motion/morph_route.dart';
import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import 'particle_burst.dart';

enum RunitButtonVariant { primary, secondary, ghost }

/// Throw from a button's action when the user backed out (e.g. closed the
/// Google picker). The button returns to idle quietly: no shake, no check mark.
class ActionCancelled implements Exception {
  const ActionCancelled();
}

/// The RunIt button. On every press:
///
/// * squashes under the finger, then springs back with a bounce;
/// * fires a particle burst + shockwave from the exact touch point (Full motion);
/// * light haptic tick.
///
/// If [onPressed] returns a Future, the button collapses into a circle with a
/// spinner, then draws a check mark with a bigger burst when it succeeds.
/// If the Future throws, the button flashes coral and shakes. Show your own
/// error message before throwing, since the button only shows the shake.
///
/// Use [onMorph] instead of [onPressed] to open a [MorphPage] that grows
/// out of this button.
class RunitButton extends StatefulWidget {
  const RunitButton({
    super.key,
    required this.label,
    this.onPressed,
    this.onMorph,
    this.icon,
    this.variant = RunitButtonVariant.primary,
    this.burst = true,
    this.height = 58,
  }) : assert(
          onPressed == null || onMorph == null,
          'Use either onPressed or onMorph, not both.',
        );

  final String label;
  final FutureOr<void> Function()? onPressed;
  final ValueChanged<MorphOrigin?>? onMorph;
  final Widget? icon;
  final RunitButtonVariant variant;
  final bool burst;
  final double height;

  @override
  State<RunitButton> createState() => _RunitButtonState();
}

enum _Phase { idle, loading, success, error }

class _RunitButtonState extends State<RunitButton>
    with TickerProviderStateMixin {
  late final AnimationController _press =
      AnimationController.unbounded(vsync: this, value: 1);
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  late final AnimationController _check = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  _Phase _phase = _Phase.idle;
  Offset? _touch;

  bool get _hasAction => widget.onPressed != null || widget.onMorph != null;
  bool get _interactive => _hasAction && _phase == _Phase.idle;

  @override
  void dispose() {
    _press.dispose();
    _shake.dispose();
    _check.dispose();
    super.dispose();
  }

  // ── Colours ────────────────────────────────────────────────────────────
  ({Color bg, Color fg, Color? border, List<Color> burst}) _colors(
    BuildContext context,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return switch (widget.variant) {
      RunitButtonVariant.primary => (
          bg: scheme.primary,
          fg: scheme.onPrimary,
          border: null,
          burst: ParticleBurst.brandColors,
        ),
      RunitButtonVariant.secondary => (
          bg: scheme.surfaceContainerLowest,
          fg: scheme.onSurface,
          border: scheme.outline,
          burst: [scheme.primary, RunitColors.mint, RunitColors.amber],
        ),
      RunitButtonVariant.ghost => (
          bg: scheme.surface.withValues(alpha: 0),
          fg: scheme.onSurface,
          border: null,
          burst: [scheme.primary, RunitColors.mint],
        ),
    };
  }

  // ── Press physics ──────────────────────────────────────────────────────
  void _spring(double target, SpringDescription spring) {
    if (Motion.of(context).isOff) {
      _press.value = 1;
      return;
    }
    _press.animateWith(
      SpringSimulation(spring, _press.value, target, _press.velocity),
    );
  }

  void _down(PointerDownEvent e) {
    if (!_interactive) return;
    _touch = e.position;
    HapticFeedback.lightImpact();
    _spring(0.93, MotionTokens.pressSpring);
  }

  void _up() {
    if (_press.value != 1) _spring(1, MotionTokens.releaseSpring);
  }

  // ── Tap ────────────────────────────────────────────────────────────────
  Future<void> _tap() async {
    if (!_interactive) return;
    final colors = _colors(context);
    final box = context.findRenderObject();
    final center = box is RenderBox
        ? box.localToGlobal(box.size.center(Offset.zero))
        : Offset.zero;

    if (widget.burst) {
      ParticleBurst.show(
        context,
        _touch ?? center,
        colors: colors.burst,
        count: widget.variant == RunitButtonVariant.primary ? 14 : 9,
        power: widget.variant == RunitButtonVariant.primary ? 1 : 0.7,
      );
    }

    final onMorph = widget.onMorph;
    if (onMorph != null) {
      onMorph(
        MorphOrigin.fromContext(
          context,
          color: widget.variant == RunitButtonVariant.ghost
              ? Theme.of(context).colorScheme.surface
              : colors.bg,
          radius: widget.height / 2,
        ),
      );
      return;
    }

    final result = widget.onPressed!();
    if (result is! Future<void>) return;

    setState(() => _phase = _Phase.loading);
    try {
      await result;
      if (!mounted) return;
      setState(() => _phase = _Phase.success);
      HapticFeedback.mediumImpact().ignore();
      unawaited(_check.forward(from: 0));
      if (widget.burst) {
        ParticleBurst.show(context, center, count: 26, power: 1.35);
      }
      await Future<void>.delayed(const Duration(milliseconds: 950));
    } on ActionCancelled {
      // Quietly back to idle (handled in finally).
    } catch (_) {
      if (!mounted) return;
      setState(() => _phase = _Phase.error);
      HapticFeedback.heavyImpact().ignore();
      unawaited(_shake.forward(from: 0));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    } finally {
      if (mounted) setState(() => _phase = _Phase.idle);
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    final colors = _colors(context);
    final collapsed = _phase == _Phase.loading || _phase == _Phase.success;
    final bg = _phase == _Phase.error ? RunitColors.coral : colors.bg;
    final fg = _phase == _Phase.error ? Colors.white : colors.fg;
    final text = Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: 16,
          color: fg,
          fontWeight: FontWeight.w700,
        );
    final morph = motion.essential(const Duration(milliseconds: 420));

    return Semantics(
      button: true,
      enabled: _hasAction,
      label: widget.label,
      onTap: _hasAction ? _tap : null,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final full = constraints.maxWidth.isFinite ? constraints.maxWidth : 280.0;
          return AnimatedBuilder(
            animation: Listenable.merge([_press, _shake]),
            builder: (context, child) {
              final s = _shake.value;
              final dx = math.sin(s * math.pi * 6) * 12 * (1 - s);
              return Transform.translate(
                offset: Offset(dx, 0),
                child: Transform.scale(scale: _press.value, child: child),
              );
            },
            child: Center(
              heightFactor: 1,
              child: Listener(
                onPointerDown: _down,
                onPointerUp: (_) => _up(),
                onPointerCancel: (_) => _up(),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _tap,
                  child: AnimatedOpacity(
                    opacity: _hasAction ? 1 : 0.45,
                    duration: morph,
                    child: AnimatedContainer(
                      duration: morph,
                      curve: MotionTokens.emphasizedCurve,
                      width: collapsed ? widget.height : full,
                      height: widget.height,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(widget.height / 2),
                        border: colors.border == null
                            ? null
                            : Border.all(color: colors.border!, width: 1.2),
                        boxShadow: widget.variant == RunitButtonVariant.primary
                            ? [
                                BoxShadow(
                                  color: bg.withValues(alpha: 0.30),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ]
                            : null,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(widget.height / 2),
                        child: AnimatedSwitcher(
                          duration: motion.essential(MotionTokens.standard),
                          switchInCurve: Curves.easeOutBack,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(scale: animation, child: child),
                          ),
                          child: _content(fg, text),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _content(Color fg, TextStyle? text) {
    switch (_phase) {
      case _Phase.loading:
        return SizedBox(
          key: const ValueKey('loading'),
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2.6, color: fg),
        );
      case _Phase.success:
        return SizedBox(
          key: const ValueKey('success'),
          width: 28,
          height: 28,
          child: CustomPaint(painter: _CheckPainter(_check, fg)),
        );
      case _Phase.idle:
      case _Phase.error:
        return Row(
          key: ValueKey(_phase),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_phase == _Phase.error) ...[
              Icon(Icons.error_outline_rounded, color: fg, size: 20),
              const SizedBox(width: 8),
            ] else if (widget.icon != null) ...[
              IconTheme(
                data: IconThemeData(color: fg, size: 20),
                child: widget.icon!,
              ),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                widget.label,
                style: text,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
              ),
            ),
          ],
        );
    }
  }
}

/// Check mark that draws itself.
class _CheckPainter extends CustomPainter {
  _CheckPainter(this.progress, this.color) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.54)
      ..lineTo(size.width * 0.42, size.height * 0.76)
      ..lineTo(size.width * 0.84, size.height * 0.28);
    final metric = path.computeMetrics().first;
    final t = Curves.easeOutCubic.transform(progress.value);
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.color != color;
}
