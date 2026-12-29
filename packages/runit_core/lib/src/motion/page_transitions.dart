import 'package:flutter/material.dart';

import 'motion.dart';

// ════════════════════════════════════════════════════════════════════════════
// Page transitions
//
//   sharedAxisX  default push: new page slides in from the right while the old
//                one slides left and fades — reversed on back.
//   slideUp      sheets and full-screen tools (map picker): rises from below,
//                the page underneath sinks back.
//   fadeThrough  unrelated content swaps (tabs): out, then in with a zoom.
//   fadeScale    pop-in for urgent screens (incoming order ring).
//   morph        see morph_route.dart — a card grows into the next page.
//
// Every transition follows the animation setting: Full as designed,
// Reduced → plain cross-fade, Off → instant.
// ════════════════════════════════════════════════════════════════════════════

enum RunitTransition { sharedAxisX, slideUp, fadeThrough, fadeScale }

double _interval(double v, double begin, double end, [Curve curve = Curves.linear]) =>
    curve.transform(((v - begin) / (end - begin)).clamp(0.0, 1.0));

bool _reversing(Animation<double> a) => a.status == AnimationStatus.reverse;

/// Applies [kind] to a page given its two route animations.
Widget runitTransition(
  RunitTransition kind,
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  final motion = Motion.of(context);
  if (motion.isOff) return child;
  if (!motion.isFull) {
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
      child: child,
    );
  }
  return switch (kind) {
    RunitTransition.sharedAxisX => _SharedAxisX(animation: animation, secondary: secondaryAnimation, child: child),
    RunitTransition.slideUp => _SlideUp(animation: animation, secondary: secondaryAnimation, child: child),
    RunitTransition.fadeThrough => _FadeThrough(animation: animation, secondary: secondaryAnimation, child: child),
    RunitTransition.fadeScale => _FadeScale(animation: animation, secondary: secondaryAnimation, child: child),
  };
}

/// Default for every route built with `builder:` in both apps.
class RunitPageTransitionsBuilder extends PageTransitionsBuilder {
  const RunitPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      runitTransition(RunitTransition.sharedAxisX, context, animation, secondaryAnimation, child);
}

/// A go_router page with a chosen transition:
///
///   GoRoute(path: '/pick', pageBuilder: (c, s) => RunitTransitionPage(
///     key: s.pageKey, kind: RunitTransition.slideUp, child: const Picker()))
class RunitTransitionPage<T> extends Page<T> {
  const RunitTransitionPage({
    required this.child,
    this.kind = RunitTransition.sharedAxisX,
    this.opaque = true,
    this.duration,
    this.reverseDuration,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  final Widget child;
  final RunitTransition kind;
  final bool opaque;

  /// On full motion, instead of the usual time for [kind].
  final Duration? duration;
  final Duration? reverseDuration;

  Duration _duration(BuildContext context) => switch (RunitMotion.peekLevel(context)) {
        MotionLevel.full => switch (kind) {
            RunitTransition.sharedAxisX => const Duration(milliseconds: 420),
            RunitTransition.slideUp => const Duration(milliseconds: 520),
            RunitTransition.fadeThrough => const Duration(milliseconds: 360),
            RunitTransition.fadeScale => const Duration(milliseconds: 380),
          },
        MotionLevel.reduced => MotionTokens.standard * 0.6,
        MotionLevel.off => Duration.zero,
      };

  @override
  Route<T> createRoute(BuildContext context) {
    final usual = _duration(context);
    final full = RunitMotion.peekLevel(context) == MotionLevel.full;
    return PageRouteBuilder<T>(
      settings: this,
      opaque: opaque,
      transitionDuration: full ? duration ?? usual : usual,
      reverseTransitionDuration: full ? reverseDuration ?? usual : usual,
      pageBuilder: (context, animation, secondaryAnimation) => child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          runitTransition(kind, context, animation, secondaryAnimation, child),
    );
  }
}

// ── Implementations ─────────────────────────────────────────────────────────

class _SharedAxisX extends StatelessWidget {
  const _SharedAxisX({required this.animation, required this.secondary, required this.child});

  final Animation<double> animation;
  final Animation<double> secondary;
  final Widget child;

  static const _shift = 36.0;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondary]),
      child: child,
      builder: (context, child) {
        final v = animation.value;
        final s = secondary.value;
        final rtl = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;

        // As the page on top: in from the right, out to the right on back.
        final inOpacity = _reversing(animation) ? _interval(v, 0.65, 1) : _interval(v, 0.3, 1, Curves.easeOut);
        final inDx = (1 - MotionTokens.emphasizedCurve.transform(v)) * _shift;

        // As the page underneath: drifts left and fades, then returns.
        final outOpacity = _reversing(secondary) ? 1 - _interval(s, 0, 0.65, Curves.easeOut) : 1 - _interval(s, 0, 0.3);
        final outDx = -MotionTokens.emphasizedCurve.transform(s) * _shift;

        return Transform.translate(
          offset: Offset((inDx + outDx) * rtl, 0),
          child: Opacity(
            opacity: (inOpacity * outOpacity).clamp(0.0, 1.0),
            child: ColoredBox(color: bg, child: child),
          ),
        );
      },
    );
  }
}

class _SlideUp extends StatelessWidget {
  const _SlideUp({required this.animation, required this.secondary, required this.child});

  final Animation<double> animation;
  final Animation<double> secondary;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rise = Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero).animate(
      CurvedAnimation(parent: animation, curve: MotionTokens.emphasizedCurve, reverseCurve: MotionTokens.exitCurve),
    );
    final sink = Tween<double>(begin: 1, end: 0.94).animate(
      CurvedAnimation(parent: secondary, curve: MotionTokens.standardCurve),
    );
    final dim = Tween<double>(begin: 1, end: 0.6).animate(secondary);
    return FadeTransition(
      opacity: dim,
      child: ScaleTransition(
        scale: sink,
        child: SlideTransition(position: rise, child: child),
      ),
    );
  }
}

class _FadeThrough extends StatelessWidget {
  const _FadeThrough({required this.animation, required this.secondary, required this.child});

  final Animation<double> animation;
  final Animation<double> secondary;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondary]),
      child: child,
      builder: (context, child) {
        final v = animation.value;
        final s = secondary.value;
        final inT = _interval(v, 0.35, 1, MotionTokens.emphasizedCurve);
        final outT = _interval(s, 0, 0.35);
        return Opacity(
          opacity: (_interval(v, 0.35, 1) * (1 - outT)).clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.92 + 0.08 * inT, child: child),
        );
      },
    );
  }
}

class _FadeScale extends StatelessWidget {
  const _FadeScale({required this.animation, required this.secondary, required this.child});

  final Animation<double> animation;
  final Animation<double> secondary;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.6)),
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.85, end: 1).animate(curved),
        child: child,
      ),
    );
  }
}

/// Keeps every tab alive and fades through when the selected one changes.
/// Inactive tabs stop ticking and ignore touches.
class FadeThroughStack extends StatefulWidget {
  const FadeThroughStack({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<FadeThroughStack> createState() => _FadeThroughStackState();
}

class _FadeThroughStackState extends State<FadeThroughStack> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, value: 1);
  late int _current = widget.index;
  int? _previous;

  @override
  void didUpdateWidget(FadeThroughStack old) {
    super.didUpdateWidget(old);
    if (widget.index != _current) {
      _previous = _current;
      _current = widget.index;
      _c.duration = Motion.of(context).essential(const Duration(milliseconds: 380));
      _c.forward(from: 0).whenCompleteOrCancel(() {
        if (mounted) setState(() => _previous = null);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = Motion.of(context).isFull;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              _tab(i, t, scale),
          ],
        );
      },
    );
  }

  Widget _tab(int i, double t, bool scale) {
    final isCurrent = i == _current;
    final isPrevious = i == _previous;
    final visible = isCurrent || isPrevious;

    var opacity = 0.0;
    var zoom = 1.0;
    if (isCurrent) {
      opacity = _previous == null ? 1 : _interval(t, 0.35, 1, Curves.easeOut);
      zoom = scale && _previous != null ? 0.94 + 0.06 * _interval(t, 0.35, 1, MotionTokens.emphasizedCurve) : 1;
    } else if (isPrevious) {
      opacity = 1 - _interval(t, 0, 0.35);
    }

    return Offstage(
      offstage: !visible,
      child: TickerMode(
        enabled: isCurrent,
        child: IgnorePointer(
          ignoring: !isCurrent,
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(scale: zoom, child: widget.children[i]),
          ),
        ),
      ),
    );
  }
}
