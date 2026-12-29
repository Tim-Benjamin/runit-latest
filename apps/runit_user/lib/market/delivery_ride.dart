import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:runit_core/runit_core.dart';

/// A runner cycling along a road, over and over, with the chosen category in
/// the box. Choose another and they dash off, then come back carrying it.
class DeliveryRide extends StatefulWidget {
  const DeliveryRide({super.key, required this.kind, this.paused = false});

  final ShopKind? kind;

  /// Stops the wheels while the ride is folded out of sight.
  final bool paused;

  static const height = 92.0;

  @override
  State<DeliveryRide> createState() => _DeliveryRideState();
}

class _DeliveryRideState extends State<DeliveryRide> with SingleTickerProviderStateMixin {
  /// 0 is just off the left edge, 1 just off the right.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 9));

  /// What is in the box. Changes only while the runner is out of sight.
  late ShopKind? _load = widget.kind;
  bool _moves = true;
  bool _dashing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moves = Motion.of(context).decorative;
    _keepRiding();
  }

  @override
  void didUpdateWidget(DeliveryRide old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind) {
      if (_moves && !widget.paused) {
        _swap();
      } else {
        _load = widget.kind;
      }
    }
    if (old.paused != widget.paused) _keepRiding();
  }

  void _keepRiding() {
    if (_moves && !widget.paused) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
      _dashing = false;
      _load = widget.kind;
      // Standing still, in view.
      if (!_moves) _c.value = 0.62;
    }
  }

  /// Off to the right, quickly, then back round with the new load.
  void _swap() {
    if (_dashing) return; // Already leaving: picks up the latest choice.
    _dashing = true;
    final left = 1 - _c.value;
    _c
        .animateTo(1, duration: Duration(milliseconds: (180 + 620 * left).round()), curve: Curves.easeIn)
        .then((_) {
      // Not reached if it was stopped on the way.
      if (!mounted) return;
      setState(() {
        _dashing = false;
        _load = widget.kind;
      });
      _c.value = 0;
      _c.repeat();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rider = SizedBox.fromSize(
      size: RiderArt.size,
      child: Stack(
        children: [
          CustomPaint(size: RiderArt.size, painter: _WheelsPainter(_c)),
          const RiderArt(),
          Positioned(
            left: 0,
            top: 2,
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: RunitColors.ink, width: 2),
              ),
              child: ShopKindArt(kind: _load, size: 28),
            ),
          ),
        ],
      ),
    );

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          height: DeliveryRide.height,
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 18,
                  child: CustomPaint(
                    painter: _RoadPainter(
                      road: scheme.surfaceContainerHigh,
                      line: dark ? scheme.outlineVariant : Colors.white,
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  bottom: 8,
                  child: AnimatedBuilder(
                    animation: _c,
                    child: rider,
                    builder: (_, child) => Transform.translate(
                      offset: Offset(
                        -RiderArt.size.width + (box.maxWidth + RiderArt.size.width) * _c.value,
                        // A small bounce from the road.
                        -math.sin(_c.value * math.pi * 36).abs() * 1.6,
                      ),
                      child: child,
                    ),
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

/// White tyres with turning spokes, under the frame.
class _WheelsPainter extends CustomPainter {
  _WheelsPainter(this.ride) : super(repaint: ride);

  final Animation<double> ride;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = Colors.white;
    final spoke = Paint()
      ..color = const Color(0xFF9BA19C)
      ..strokeWidth = 1.4;
    for (final hub in RiderArt.wheels) {
      canvas.drawCircle(hub, 10, fill);
      for (var i = 0; i < 3; i++) {
        final arm = Offset.fromDirection(ride.value * math.pi * 14 + i * math.pi / 3, 9);
        canvas.drawLine(hub - arm, hub + arm, spoke);
      }
    }
  }

  @override
  bool shouldRepaint(_WheelsPainter old) => old.ride != ride;
}

class _RoadPainter extends CustomPainter {
  const _RoadPainter({required this.road, required this.line});

  final Color road;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = road);
    final dash = Paint()
      ..color = line
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var x = 8.0; x < size.width; x += 28) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(x + 14, size.height / 2), dash);
    }
  }

  @override
  bool shouldRepaint(_RoadPainter old) => old.road != road || old.line != line;
}
