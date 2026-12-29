import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:runit_core/runit_core.dart';

import 'market_widgets.dart';

/// Goes up each time an item lands in the cart; the count bubble bounces.
final _landed = ValueNotifier<int>(0);

/// Marks where flying items land. The newest one on screen wins (the shop
/// page's bar over the tab's button).
class CartTarget extends StatefulWidget {
  const CartTarget({super.key, required this.child});

  final Widget child;

  @override
  State<CartTarget> createState() => _CartTargetState();
}

class _CartTargetState extends State<CartTarget> {
  static final _bounce = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1, end: 1.35), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.35, end: 0.92), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 0.92, end: 1), weight: 1),
  ]);

  static final _all = <_CartTargetState>[];

  /// Bounces only for items that land after this was built.
  final int _since = _landed.value;

  @override
  void initState() {
    super.initState();
    _all.add(this);
  }

  @override
  void dispose() {
    _all.remove(this);
    super.dispose();
  }

  Offset? get _center {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final c = box.localToGlobal(box.size.center(Offset.zero));
    return c.isFinite ? c : null;
  }

  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: _landed,
      builder: (_, n, child) => TweenAnimationBuilder<double>(
        key: ValueKey(n),
        tween: Tween(begin: n == _since ? 1 : 0, end: 1),
        duration: motion.essential(const Duration(milliseconds: 380)),
        builder: (_, t, child) => Transform.scale(scale: _bounce.transform(t), child: child),
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// Sends a small round photo in an arc from [from] to the cart.
void flyToCart(BuildContext context, {required Rect from, String? photo}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null || !Motion.of(context).decorative) {
    _landed.value++;
    return;
  }
  final size = MediaQuery.sizeOf(context);
  final safe = MediaQuery.viewPaddingOf(context).bottom;
  final found = _CartTargetState._all.lastOrNull?._center ?? Offset(size.width / 2, size.height);
  // The bar may still be sliding in from below: aim where it comes to rest.
  final to = Offset(
    found.dx.clamp(Space.gutter + 28, size.width - Space.gutter - 34),
    found.dy.clamp(0.0, size.height - safe - 46),
  );
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Flight(
      from: from.center,
      to: to,
      photo: photo,
      onLanded: () {
        entry
          ..remove()
          ..dispose();
        _landed.value++;
      },
    ),
  );
  overlay.insert(entry);
}

class _Flight extends StatefulWidget {
  const _Flight({required this.from, required this.to, required this.photo, required this.onLanded});

  final Offset from;
  final Offset to;
  final String? photo;
  final VoidCallback onLanded;

  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> with SingleTickerProviderStateMixin {
  static const _size = 60.0;
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 540));

  @override
  void initState() {
    super.initState();
    _c
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onLanded();
      })
      ..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.from, b = widget.to;
    // Tossed up a little, growing, then dropped into the cart, shrinking.
    final top = Offset(lerpDouble(a.dx, b.dx, 0.35)!, (a.dy < b.dy ? a.dy : b.dy) - 60);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final v = _c.value;
          final rising = v < 0.4;
          final t = rising
              ? const Cubic(0.2, 0.6, 0.4, 1).transform(v / 0.4)
              : const Cubic(0.5, 0, 0.9, 0.6).transform((v - 0.4) / 0.6);
          final p = rising ? Offset.lerp(a, top, t)! : Offset.lerp(top, b, t)!;
          final scale = rising ? lerpDouble(0.8, 1.1, t)! : lerpDouble(1.1, 0.4, t)!;
          return Stack(
            children: [
              Positioned(
                left: p.dx - _size / 2,
                top: p.dy - _size / 2,
                width: _size,
                height: _size,
                child: Transform.scale(scale: scale, child: child),
              ),
            ],
          );
        },
        child: DecoratedBox(
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: ClipOval(child: NetPhoto(widget.photo, icon: Icons.shopping_bag_outlined)),
          ),
        ),
      ),
    );
  }
}
