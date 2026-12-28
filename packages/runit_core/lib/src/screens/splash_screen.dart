import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../widgets/runit_wordmark.dart';

/// Brand moment shown after the native splash. Calls [onDone] when finished;
/// later this is where we'll also wait for the auth session to restore.
class RunitSplashScreen extends StatefulWidget {
  const RunitSplashScreen({
    super.key,
    required this.onDone,
    this.suffix,
    this.tagline = 'Campus runs, sorted.',
  });

  final VoidCallback onDone;
  final String? suffix;
  final String tagline;

  @override
  State<RunitSplashScreen> createState() => _RunitSplashScreenState();
}

class _RunitSplashScreenState extends State<RunitSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  late final CurvedAnimation _mark = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.55, curve: Curves.easeOutBack),
  );
  late final CurvedAnimation _tagline = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.35, 0.8, curve: MotionTokens.emphasizedCurve),
  );
  Timer? _done;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    final motion = Motion.of(context);
    final hold = switch (motion.level) {
      MotionLevel.full => const Duration(milliseconds: 1700),
      MotionLevel.reduced => const Duration(milliseconds: 1000),
      MotionLevel.off => const Duration(milliseconds: 500),
    };

    if (motion.isOff) {
      _controller.value = 1;
    } else {
      _controller
        ..duration = motion.essential(const Duration(milliseconds: 1200))
        ..forward();
    }
    _done = Timer(hold, () {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _done?.cancel();
    _mark.dispose();
    _tagline.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: RunitColors.cyprus,
        body: Center(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final m = _mark.value;
              final g = _tagline.value;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Opacity(
                    opacity: m.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.8 + 0.2 * m,
                      child: RunitWordmark(
                        size: 56,
                        color: RunitColors.sand,
                        suffix: widget.suffix,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Opacity(
                    opacity: g.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - g)),
                      child: Text(
                        widget.tagline,
                        style: text.titleMedium?.copyWith(
                          color: RunitColors.sand.withValues(alpha: 0.75),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
