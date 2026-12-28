import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';

/// "★ 4.8 (12)", or "New runner" before the first rating.
String ratingLabel(double? rating, int count) =>
    rating == null || count == 0 ? 'New runner' : '★ ${rating.toStringAsFixed(1)} ($count)';

/// Five stars to tap. Chosen stars pop in one after another.
class RatingStars extends StatelessWidget {
  const RatingStars({super.key, required this.value, this.onChanged, this.size = 40});

  /// 0 (nothing picked yet) to 5.
  final int value;

  /// Null makes it read-only.
  final ValueChanged<int>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = Motion.of(context);
    final onChanged = this.onChanged;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            tooltip: i == 1 ? '1 star' : '$i stars',
            isSelected: i <= value,
            iconSize: size,
            padding: const EdgeInsets.all(4),
            onPressed: onChanged == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onChanged(i);
                  },
            icon: AnimatedScale(
              scale: i <= value ? 1 : 0.86,
              duration: motion.essential(Duration(milliseconds: 220 + 40 * i)),
              curve: Curves.easeOutBack,
              child: Icon(
                i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
                color: i <= value ? RunitColors.amber : scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
