import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/order_details.dart';
import '../data/order_models.dart';
import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../theme/runit_tokens.dart';

/// Vertical delivery timeline: Placed → Runner assigned → Picked up →
/// Arrived → Delivered. The line fills to the current step; the current
/// dot breathes.
class OrderStatusTimeline extends StatelessWidget {
  const OrderStatusTimeline({super.key, required this.order});

  final RunitOrder order;

  static const _steps = [
    (OrderStatus.pending, 'Order placed'),
    (OrderStatus.accepted, 'Runner assigned'),
    (OrderStatus.onTheWay, 'Picked up, on the way'),
    (OrderStatus.arrived, 'Runner has arrived'),
    (OrderStatus.delivered, 'Delivered'),
  ];

  int get _current => switch (order.status) {
        OrderStatus.pending => 0,
        OrderStatus.accepted => 1,
        OrderStatus.onTheWay => 2,
        OrderStatus.arrived => 3,
        OrderStatus.delivered => 4,
        _ => 0,
      };

  DateTime? _timeFor(int i) => switch (i) {
        0 => order.createdAt,
        1 => order.acceptedAt,
        2 => order.pickedUpAt,
        3 => order.arrivedAt,
        4 => order.deliveredAt,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final duration = Motion.of(context).essential(MotionTokens.emphasized);
    final current = _current;

    return Column(
      children: [
        for (var i = 0; i < _steps.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 28,
                  child: Column(
                    children: [
                      _Dot(done: i < current, current: i == current),
                      if (i < _steps.length - 1)
                        Expanded(
                          child: Container(
                            width: 3,
                            margin: const EdgeInsets.symmetric(vertical: 2),
                            decoration: BoxDecoration(
                              color: scheme.outlineVariant,
                              borderRadius: BorderRadius.circular(2),
                            ),
                            alignment: Alignment.topCenter,
                            child: AnimatedFractionallySizedBox(
                              alignment: Alignment.topCenter,
                              duration: duration,
                              curve: MotionTokens.emphasizedCurve,
                              heightFactor: i < current ? 1 : 0,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: RunitColors.mint,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: Space.lg),
                    child: Row(
                      children: [
                        Expanded(
                          child: AnimatedDefaultTextStyle(
                            duration: duration,
                            style: (text.bodyLarge ?? const TextStyle()).copyWith(
                              fontWeight: i == current ? FontWeight.w800 : FontWeight.w500,
                              color: i <= current ? scheme.onSurface : scheme.onSurfaceVariant,
                            ),
                            child: Text(_steps[i].$2),
                          ),
                        ),
                        if (_timeFor(i) case final t? when i <= current)
                          Text(
                            TimeOfDay.fromDateTime(t).format(context),
                            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Dot extends StatefulWidget {
  const _Dot({required this.done, required this.current});

  final bool done;
  final bool current;

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Dot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.current && Motion.of(context).decorative) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = Motion.of(context).essential(MotionTokens.standard);
    final on = widget.done || widget.current;
    return SizedBox(
      width: 28,
      height: 28,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.current)
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, _) => Container(
                width: 16 + 12 * _pulse.value,
                height: 16 + 12 * _pulse.value,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: RunitColors.mint.withValues(alpha: 0.35 * (1 - _pulse.value)),
                ),
              ),
            ),
          AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutBack,
            width: on ? 18 : 14,
            height: on ? 18 : 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? RunitColors.mint : scheme.surface,
              border: Border.all(color: on ? RunitColors.mint : scheme.outline, width: 2),
            ),
            child: widget.done
                ? const Icon(Icons.check_rounded, size: 12, color: RunitColors.cyprusInk)
                : null,
          ),
        ],
      ),
    );
  }
}

/// "Finding a runner" radar: sweeping beam, expanding rings and runner
/// blips that light up as the beam passes them.
class DispatchRadar extends StatefulWidget {
  const DispatchRadar({super.key, this.size = 220});

  final double size;

  @override
  State<DispatchRadar> createState() => _DispatchRadarState();
}

class _DispatchRadarState extends State<DispatchRadar> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context).isOff) {
      _sweep
        ..stop()
        ..value = 0.3;
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _RadarPainter(_sweep, onDark: Theme.of(context).brightness == Brightness.dark),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.anim, {required this.onDark}) : super(repaint: anim);

  final Animation<double> anim;
  final bool onDark;

  static const _blips = [
    (0.35, 0.55), (1.6, 0.8), (2.6, 0.4), (3.9, 0.7), (5.1, 0.6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final t = anim.value;
    final base = onDark ? RunitColors.sand : RunitColors.cyprus;

    // Rings.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = base.withValues(alpha: 0.18);
    for (final f in [0.33, 0.66, 1.0]) {
      canvas.drawCircle(c, r * f - 1, ring);
    }

    // Expanding pulse.
    final p = (t * 2) % 1.0;
    canvas.drawCircle(
      c,
      r * p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = RunitColors.mint.withValues(alpha: 0.5 * (1 - p)),
    );

    // Sweep beam.
    final angle = t * math.pi * 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(
      rect,
      angle - 0.9,
      0.9,
      true,
      Paint()
        ..shader = SweepGradient(
          endAngle: 0.9,
          colors: [RunitColors.mint.withValues(alpha: 0), RunitColors.mint.withValues(alpha: 0.35)],
          transform: GradientRotation(angle - 0.9),
        ).createShader(rect),
    );

    // Blips: brightest just after the beam passes.
    for (final (a, d) in _blips) {
      final since = ((angle - a) % (math.pi * 2)) / (math.pi * 2);
      final glow = (1 - since * 2.5).clamp(0.15, 1.0);
      final pos = c + Offset(math.cos(a), math.sin(a)) * (r * d);
      canvas.drawCircle(pos, 5, Paint()..color = RunitColors.mint.withValues(alpha: glow));
    }

    // You (centre).
    canvas.drawCircle(c, 9, Paint()..color = RunitColors.amber);
    canvas.drawCircle(
      c,
      9,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = onDark ? RunitColors.cyprusInk : Colors.white,
    );
  }

  @override
  bool shouldRepaint(_RadarPainter old) => old.onDark != onDark;
}

/// Small status pill: coloured dot + label.
class OrderStatusPill extends StatelessWidget {
  const OrderStatusPill({super.key, required this.status});

  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final color = status.color(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: Corners.pill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(
            status.label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ],
      ),
    );
  }
}

/// Category icon in a soft rounded square.
class CategoryBadge extends StatelessWidget {
  const CategoryBadge({super.key, required this.category, this.size = 44});

  final OrderCategory category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(category.icon, color: scheme.primary, size: size * 0.5),
    );
  }
}

/// The customer's answers as a checklist the runner can tick off while
/// shopping. Multi-line answers (shopping lists) become one row per line.
/// Ticks live only on this screen.
class OrderDetailsChecklist extends StatefulWidget {
  const OrderDetailsChecklist({super.key, required this.order});

  final RunitOrder order;

  @override
  State<OrderDetailsChecklist> createState() => _OrderDetailsChecklistState();
}

class _OrderDetailsChecklistState extends State<OrderDetailsChecklist> {
  final _ticked = <int>{};

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final duration = Motion.of(context).essential(MotionTokens.standard);

    final rows = <(String?, String)>[];
    for (final (label, value) in widget.order.detailRows) {
      final lines = value.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (lines.length > 1) {
        rows.add((label, lines.first));
        for (final l in lines.skip(1)) {
          rows.add((null, l));
        }
      } else {
        rows.add((label, value));
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        for (final (i, (label, value)) in rows.indexed)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _ticked.contains(i) ? _ticked.remove(i) : _ticked.add(i)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutBack,
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.only(top: 1),
                    decoration: BoxDecoration(
                      color: _ticked.contains(i) ? RunitColors.mint : Colors.transparent,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: _ticked.contains(i) ? RunitColors.mint : scheme.outline, width: 2),
                    ),
                    child: _ticked.contains(i)
                        ? const Icon(Icons.check_rounded, size: 16, color: RunitColors.cyprusInk)
                        : null,
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: AnimatedDefaultTextStyle(
                      duration: duration,
                      style: (text.bodyMedium ?? const TextStyle()).copyWith(
                        color: _ticked.contains(i) ? scheme.onSurfaceVariant : scheme.onSurface,
                        decoration: _ticked.contains(i) ? TextDecoration.lineThrough : null,
                      ),
                      child: Text.rich(TextSpan(children: [
                        if (label != null)
                          TextSpan(text: '$label  ', style: const TextStyle(fontWeight: FontWeight.w800)),
                        TextSpan(text: value),
                      ])),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
