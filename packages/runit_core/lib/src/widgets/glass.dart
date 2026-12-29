import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Frosted glass: blurs whatever is behind it under a thin milky film.
///
/// Put a [BackdropGroup] above several of these, so they share one blur
/// instead of each paying for its own.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.borderRadius, required this.child, this.outline});

  final BorderRadius borderRadius;
  final Widget child;

  /// Drawn thicker, to mark the chosen one. Null is the usual light edge.
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter.grouped(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: DecoratedBox(
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: dark ? 0.10 : 0.46)),
          // On top, so a thicker edge doesn't push the content.
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(
                color: outline ?? Colors.white.withValues(alpha: dark ? 0.18 : 0.85),
                width: outline == null ? 1.2 : 2.2,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Soft round patch of colour to sit behind [Glass].
class Glow extends StatelessWidget {
  const Glow({super.key, required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 320),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
          ),
        ),
      );
}
