import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'motion.dart';

/// Where a morph transition starts: the tapped widget's on-screen rectangle,
/// colour and corner radius.
@immutable
class MorphOrigin {
  const MorphOrigin({
    required this.rect,
    required this.color,
    required this.radius,
  });

  final Rect rect;
  final Color color;
  final double radius;

  /// Measures the widget that owns [context].
  static MorphOrigin? fromContext(
    BuildContext context, {
    required Color color,
    double? radius,
  }) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return MorphOrigin(
      rect: rect,
      color: color,
      radius: radius ?? box.size.shortestSide / 2,
    );
  }
}

/// A page that grows out of the widget that opened it (Material's
/// "container transform"), and shrinks back into it when you go back.
///
/// With go_router:
///
///   GoRoute(
///     path: '/auth',
///     pageBuilder: (context, state) => MorphPage(
///       key: state.pageKey,
///       origin: state.extra is MorphOrigin ? state.extra as MorphOrigin : null,
///       child: const AuthScreen(),
///     ),
///   )
///
/// Full motion → morph. Reduced → cross-fade. Off → instant.
/// Without an origin it falls back to a cross-fade.
///
/// By default the box is a plain colour until the page fades in. With
/// [reveal] the page itself is there from the first frame and the box is a
/// growing window onto it, so anything moving on the page is seen.
class MorphPage<T> extends Page<T> {
  const MorphPage({
    required this.child,
    this.origin,
    this.reveal = false,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  final Widget child;
  final MorphOrigin? origin;
  final bool reveal;

  @override
  Route<T> createRoute(BuildContext context) {
    final duration = switch (RunitMotion.peekLevel(context)) {
      MotionLevel.full => Duration(milliseconds: reveal ? 440 : 620),
      MotionLevel.reduced => MotionTokens.standard,
      MotionLevel.off => Duration.zero,
    };
    final quicker = reveal && duration > MotionTokens.standard;

    return PageRouteBuilder<T>(
      settings: this,
      transitionDuration: duration,
      reverseTransitionDuration: quicker ? MotionTokens.standard : duration,
      pageBuilder: (context, animation, secondaryAnimation) => child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          reveal && origin != null
              ? _RevealTransition(animation: animation, origin: origin!, child: child)
              : _MorphTransition(animation: animation, origin: origin, child: child),
    );
  }
}

class _MorphTransition extends StatelessWidget {
  const _MorphTransition({
    required this.animation,
    required this.origin,
    required this.child,
  });

  final Animation<double> animation;
  final MorphOrigin? origin;
  final Widget child;

  static double _segment(double v, double start, double end) =>
      ((v - start) / (end - start)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    if (motion.isOff) return child;

    final o = origin;
    if (!motion.isFull || o == null) {
      return FadeTransition(
        opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
        child: child,
      );
    }

    final screen = MediaQuery.sizeOf(context);
    final full = Offset.zero & screen;
    final surface = Theme.of(context).colorScheme.surface;

    // The structure below never changes between frames, so the page's
    // state survives the whole transition.
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final v = animation.value;
        final t = MotionTokens.emphasizedCurve.transform(v);
        final rect = Rect.lerp(o.rect, full, t)!;
        final radius = lerpDouble(o.radius, 0, Curves.easeIn.transform(v))!;
        final color = Color.lerp(
          o.color,
          surface,
          Curves.easeInOut.transform(_segment(v, 0.15, 0.7)),
        )!;
        final contentOpacity = Curves.easeOut.transform(_segment(v, 0.4, 1));

        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: ColoredBox(
                  color: color,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: -rect.left,
                        top: -rect.top,
                        width: screen.width,
                        height: screen.height,
                        child: Opacity(opacity: contentOpacity, child: child),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// [MorphPage.reveal]: the page sits still at full size and a window onto it
/// grows from the tapped card. Going back, the window closes onto the card
/// and only then fades, uncovering it.
class _RevealTransition extends StatelessWidget {
  const _RevealTransition({required this.animation, required this.origin, required this.child});

  final Animation<double> animation;
  final MorphOrigin origin;
  final Widget child;

  static const _closing = Cubic(0.3, 0, 0.2, 1);

  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    if (motion.isOff) return child;
    if (!motion.isFull) {
      return FadeTransition(opacity: animation.drive(CurveTween(curve: Curves.easeOut)), child: child);
    }
    final full = Offset.zero & MediaQuery.sizeOf(context);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final v = animation.value;
        final double open;
        var opacity = 1.0;
        if (animation.status == AnimationStatus.reverse) {
          final done = 1 - v;
          open = 1 - _closing.transform((done / 0.85).clamp(0.0, 1.0));
          opacity = (v / 0.15).clamp(0.0, 1.0);
        } else {
          open = MotionTokens.emphasizedCurve.transform(v);
        }
        // Same widgets on every frame, so the page keeps its state.
        return Opacity(
          opacity: opacity,
          child: ClipRRect(
            clipBehavior: open >= 1 ? Clip.none : Clip.antiAlias,
            clipper: _WindowClipper(
              RRect.fromRectAndRadius(
                Rect.lerp(origin.rect, full, open)!,
                Radius.circular(origin.radius * (1 - open)),
              ),
            ),
            child: child,
          ),
        );
      },
    );
  }
}

class _WindowClipper extends CustomClipper<RRect> {
  const _WindowClipper(this.window);

  final RRect window;

  @override
  RRect getClip(Size size) => window;

  @override
  bool shouldReclip(_WindowClipper old) => old.window != window;
}
