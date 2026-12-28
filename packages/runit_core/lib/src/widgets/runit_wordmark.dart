import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/runit_colors.dart';
import '../theme/runit_theme.dart';

/// "RunIt" wordmark with the mint live-dot. Placeholder until a final logo
/// exists — swap the internals, keep the API.
class RunitWordmark extends StatelessWidget {
  const RunitWordmark({
    super.key,
    this.size = 40,
    this.color,
    this.suffix,
  });

  final double size;
  final Color? color;

  /// Small label after the mark, e.g. "Runner".
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Theme.of(context).colorScheme.onSurface;
    final style = GoogleFonts.getFont(
      RunitTheme.displayFont,
      textStyle: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w800,
        letterSpacing: -size * 0.045,
        height: 1,
        color: ink,
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text('RunIt', style: style),
        Padding(
          padding: EdgeInsets.only(left: size * 0.06, bottom: size * 0.12),
          child: Container(
            width: size * 0.2,
            height: size * 0.2,
            decoration: const BoxDecoration(
              color: RunitColors.mint,
              shape: BoxShape.circle,
            ),
          ),
        ),
        if (suffix != null)
          Padding(
            padding: EdgeInsets.only(left: size * 0.22, bottom: size * 0.1),
            child: Text(
              suffix!,
              style: style.copyWith(
                fontSize: size * 0.42,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
                color: ink.withValues(alpha: 0.7),
              ),
            ),
          ),
      ],
    );
  }
}
