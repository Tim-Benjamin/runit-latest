import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';

/// Confetti-style burst + shockwave ring, fired from a point on screen.
///
///   ParticleBurst.show(context, details.globalPosition);
///
/// Drawn in the root overlay, so particles can fly outside the widget that
/// fired them. Only runs on Full motion; does nothing on Reduced or Off.
abstract final class ParticleBurst {
  static const brandColors = [
    RunitColors.mint,
    RunitColors.sand,
    RunitColors.amber,
    Color(0xFF7FE8D3),
  ];

  static void show(
    BuildContext context,
    Offset globalPosition, {
    List<Color> colors = brandColors,
    int count = 14,
    double power = 1,
    bool ring = true,
  }) {
    if (!Motion.of(context).decorative) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final overlayBox = overlay.context.findRenderObject();
    final origin = overlayBox is RenderBox
        ? overlayBox.globalToLocal(globalPosition)
        : globalPosition;

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Burst(
        origin: origin,
        colors: colors,
        count: count,
        power: power,
        ring: ring,
        onDone: () {
          if (entry.mounted) entry.remove();
        },
      ),
    );
    overlay.insert(entry);
  }
}

class _Particle {
  _Particle(math.Random r, List<Color> colors, double power)
      : angle = r.nextDouble() * math.pi * 2,
        speed = (180 + r.nextDouble() * 260) * power,
        size = 2.5 + r.nextDouble() * 3.5,
        spin = (r.nextDouble() - 0.5) * 14,
        square = r.nextBool(),
        color = colors[r.nextInt(colors.length)];

  final double angle;
  final double speed; // px / s
  final double size;
  final double spin; // rad / s
  final bool square;
  final Color color;
}

class _Burst extends StatefulWidget {
  const _Burst({
    required this.origin,
    required this.colors,
    required this.count,
    required this.power,
    required this.ring,
    required this.onDone,
  });

  final Offset origin;
  final List<Color> colors;
  final int count;
  final double power;
  final bool ring;
  final VoidCallback onDone;

  @override
  State<_Burst> createState() => _BurstState();
}

class _BurstState extends State<_Burst> with SingleTickerProviderStateMixin {
  static const _life = Duration(milliseconds: 850);

  late final AnimationController _controller =
      AnimationController(vsync: this, duration: _life)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone();
        })
        ..forward();

  late final List<_Particle> _particles = List.generate(
    widget.count,
    (_) => _Particle(math.Random(), widget.colors, widget.power),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _BurstPainter(
              animation: _controller,
              origin: widget.origin,
              particles: _particles,
              ring: widget.ring,
              seconds: _life.inMilliseconds / 1000,
            ),
          ),
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter({
    required this.animation,
    required this.origin,
    required this.particles,
    required this.ring,
    required this.seconds,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Offset origin;
  final List<_Particle> particles;
  final bool ring;
  final double seconds;

  static const _gravity = 900.0; // px / s²
  static const _drag = 2.2; // velocity decay per second

  @override
  void paint(Canvas canvas, Size size) {
    final v = animation.value;
    final t = v * seconds;

    // Shockwave ring.
    if (ring) {
      final q = (v * 1.8).clamp(0.0, 1.0);
      if (q < 1) {
        canvas.drawCircle(
          origin,
          10 + 64 * Curves.easeOutCubic.transform(q),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 * (1 - q) + 0.5
            ..color = RunitColors.mint.withValues(alpha: 0.6 * (1 - q)),
        );
      }
    }

    // Particles: launched outward, slowed by drag, pulled down by gravity.
    final decay = (1 - math.exp(-_drag * t)) / _drag; // ∫ e^(-drag·t) dt
    final fade = math.pow(1 - v, 1.4).toDouble();
    final paint = Paint();

    for (final p in particles) {
      final dx = math.cos(p.angle) * p.speed * decay;
      final dy = math.sin(p.angle) * p.speed * decay + 0.5 * _gravity * t * t * 0.35;
      final pos = origin + Offset(dx, dy);
      paint.color = p.color.withValues(alpha: fade);
      final s = p.size * (1 - v * 0.4);

      if (p.square) {
        canvas
          ..save()
          ..translate(pos.dx, pos.dy)
          ..rotate(p.spin * t)
          ..drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: s * 1.8, height: s * 1.1),
              const Radius.circular(1.5),
            ),
            paint,
          )
          ..restore();
      } else {
        canvas.drawCircle(pos, s * 0.75, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => false;
}
