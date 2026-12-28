import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';

/// Signature RunIt illustration: a runner travels a route across a stylised
/// campus from a shop to a delivery pin, which pulses on arrival.
///
/// Painted straight to the canvas (no images), so it stays sharp at any size.
/// * Full    → loops forever.
/// * Reduced → plays the trip once, then rests at the destination.
/// * Off     → static, runner already at the destination.
class CampusRouteAnimation extends StatefulWidget {
  const CampusRouteAnimation({
    super.key,
    this.onDark = true,
    this.cycle = const Duration(milliseconds: 3800),
  });

  /// True when drawn on a Cyprus background, false on Sand.
  final bool onDark;
  final Duration cycle;

  @override
  State<CampusRouteAnimation> createState() => _CampusRouteAnimationState();
}

class _CampusRouteAnimationState extends State<CampusRouteAnimation>
    with SingleTickerProviderStateMixin {
  /// Fraction of the cycle spent travelling; the rest is the arrival pulse.
  static const _arrive = 0.72;

  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.cycle);
  MotionLevel? _level;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final level = Motion.of(context).level;
    if (level == _level) return;
    _level = level;

    switch (level) {
      case MotionLevel.full:
        _controller.repeat();
      case MotionLevel.reduced:
        _controller
          ..stop()
          ..value = 0
          ..animateTo(
            _arrive,
            duration: widget.cycle * _arrive,
            curve: Curves.linear,
          );
      case MotionLevel.off:
        _controller
          ..stop()
          ..value = _arrive;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _CampusRoutePainter(
          animation: _controller,
          arriveAt: _arrive,
          onDark: widget.onDark,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _CampusRoutePainter extends CustomPainter {
  _CampusRoutePainter({
    required this.animation,
    required this.arriveAt,
    required this.onDark,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final double arriveAt;
  final bool onDark;

  Color get _base => onDark ? RunitColors.sand : RunitColors.cyprus;

  Path _route(Size s) {
    final w = s.width, h = s.height;
    return Path()
      ..moveTo(w * 0.14, h * 0.80)
      ..cubicTo(w * 0.14, h * 0.48, w * 0.36, h * 0.66, w * 0.50, h * 0.52)
      ..cubicTo(w * 0.64, h * 0.38, w * 0.86, h * 0.46, w * 0.84, h * 0.22);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = animation.value;

    _paintCampus(canvas, size);

    final route = _route(size);
    final metric = route.computeMetrics().first;
    final length = metric.length;

    // Travel progress, eased so the runner sets off and arrives softly.
    final travel = Curves.easeInOutCubic.transform((t / arriveAt).clamp(0.0, 1.0));

    // 1 — the full route, dashed and faint.
    final dashPaint = Paint()
      ..color = _base.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    const dash = 8.0, gap = 7.0;
    for (var d = 0.0; d < length; d += dash + gap) {
      canvas.drawPath(metric.extractPath(d, math.min(d + dash, length)), dashPaint);
    }

    // 2 — the distance covered so far, solid mint with a soft glow.
    final covered = metric.extractPath(0, length * travel);
    canvas.drawPath(
      covered,
      Paint()
        ..color = RunitColors.mint.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(
      covered,
      Paint()
        ..color = RunitColors.mint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );

    // 3 — shop (start) and delivery pin (end).
    final start = metric.getTangentForOffset(0)!.position;
    final end = metric.getTangentForOffset(length)!.position;
    _paintShop(canvas, start);

    if (t > arriveAt) {
      final p = (t - arriveAt) / (1 - arriveAt);
      for (final lag in [0.0, 0.35]) {
        final q = ((p - lag) / (1 - lag)).clamp(0.0, 1.0);
        if (q <= 0) continue;
        canvas.drawCircle(
          end,
          12 + 30 * Curves.easeOutCubic.transform(q),
          Paint()
            ..color = RunitColors.amber.withValues(alpha: 0.55 * (1 - q))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
    _paintPin(canvas, end);

    // 4 — the runner.
    final head = metric.getTangentForOffset(length * travel)!.position;
    canvas.drawCircle(
      head,
      18,
      Paint()
        ..color = RunitColors.mint.withValues(alpha: 0.30)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(head, 10, Paint()..color = RunitColors.mint);
    canvas.drawCircle(
      head,
      10,
      Paint()
        ..color = onDark ? RunitColors.cyprusInk : Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  /// Faint dot grid and building blocks — reads as "a map" without detail.
  void _paintCampus(Canvas canvas, Size s) {
    final dot = Paint()..color = _base.withValues(alpha: 0.10);
    const step = 22.0;
    for (var y = step / 2; y < s.height; y += step) {
      for (var x = step / 2; x < s.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1.1, dot);
      }
    }

    final block = Paint()..color = _base.withValues(alpha: onDark ? 0.07 : 0.06);
    final w = s.width, h = s.height;
    for (final r in [
      Rect.fromLTWH(w * 0.04, h * 0.10, w * 0.26, h * 0.22),
      Rect.fromLTWH(w * 0.36, h * 0.06, w * 0.20, h * 0.30),
      Rect.fromLTWH(w * 0.60, h * 0.58, w * 0.32, h * 0.22),
      Rect.fromLTWH(w * 0.26, h * 0.74, w * 0.24, h * 0.18),
    ]) {
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(10)), block);
    }
  }

  void _paintShop(Canvas canvas, Offset c) {
    canvas.drawCircle(c, 15, Paint()..color = onDark ? RunitColors.sand : RunitColors.cyprus);
    final ink = Paint()..color = onDark ? RunitColors.cyprus : RunitColors.sand;
    // Simple shop glyph: awning + body.
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c + const Offset(0, 2.5), width: 12, height: 8),
      const Radius.circular(1.5),
    );
    canvas.drawRRect(body, ink);
    final awning = Path()
      ..moveTo(c.dx - 8, c.dy - 2)
      ..lineTo(c.dx - 6, c.dy - 7)
      ..lineTo(c.dx + 6, c.dy - 7)
      ..lineTo(c.dx + 8, c.dy - 2)
      ..close();
    canvas.drawPath(awning, ink);
  }

  void _paintPin(Canvas canvas, Offset tip) {
    // Teardrop pin whose point sits on the route end.
    const r = 12.0;
    final center = tip - const Offset(0, r * 1.9);
    final pin = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(center.dx - r * 1.05, center.dy + r * 0.9, center.dx - r, center.dy)
      ..arcTo(Rect.fromCircle(center: center, radius: r), math.pi, math.pi, false)
      ..quadraticBezierTo(center.dx + r * 1.05, center.dy + r * 0.9, tip.dx, tip.dy)
      ..close();
    canvas.drawShadow(pin, Colors.black, 4, false);
    canvas.drawPath(pin, Paint()..color = RunitColors.amber);
    canvas.drawCircle(center, r * 0.42, Paint()..color = RunitColors.cyprusInk);
  }

  @override
  bool shouldRepaint(_CampusRoutePainter old) =>
      old.onDark != onDark || old.arriveAt != arriveAt;
}
