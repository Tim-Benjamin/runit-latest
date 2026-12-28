import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../motion/page_transitions.dart';
import 'runit_colors.dart';
import 'runit_tokens.dart';

/// Light (Sand) and dark (Cyprus) themes shared by both apps.
///
/// Type: Bricolage Grotesque for display/headlines (characterful, condensed),
/// Plus Jakarta Sans for everything else (clean, very legible at small sizes).
abstract final class RunitTheme {
  static const displayFont = 'Bricolage Grotesque';
  static const bodyFont = 'Plus Jakarta Sans';

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ColorScheme _scheme(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const ColorScheme(
        brightness: Brightness.dark,
        primary: RunitColors.sand,
        onPrimary: RunitColors.cyprus,
        primaryContainer: RunitColors.cyprusDeep,
        onPrimaryContainer: RunitColors.sand,
        secondary: RunitColors.mint,
        onSecondary: RunitColors.cyprusInk,
        tertiary: RunitColors.amber,
        onTertiary: RunitColors.cyprusInk,
        error: Color(0xFFFF7A66),
        onError: RunitColors.cyprusInk,
        surface: RunitColors.cyprusInk,
        onSurface: RunitColors.sand,
        onSurfaceVariant: RunitColors.mutedOnDark,
        surfaceContainerLowest: Color(0xFF001A18),
        surfaceContainerLow: Color(0xFF012825),
        surfaceContainer: Color(0xFF032F2B),
        surfaceContainerHigh: Color(0xFF073833),
        surfaceContainerHighest: Color(0xFF0C423C),
        outline: Color(0xFF2C5A54),
        outlineVariant: Color(0xFF184540),
        inverseSurface: RunitColors.sand,
        onInverseSurface: RunitColors.cyprus,
        shadow: Colors.black,
        scrim: Colors.black,
      );
    }
    return const ColorScheme(
      brightness: Brightness.light,
      primary: RunitColors.cyprus,
      onPrimary: RunitColors.sand,
      primaryContainer: Color(0xFFCFE3DE),
      onPrimaryContainer: RunitColors.cyprus,
      secondary: RunitColors.mint,
      onSecondary: RunitColors.cyprusInk,
      tertiary: RunitColors.amber,
      onTertiary: RunitColors.ink,
      error: RunitColors.coral,
      onError: Colors.white,
      surface: RunitColors.sand,
      onSurface: RunitColors.ink,
      onSurfaceVariant: RunitColors.muted,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: RunitColors.paper,
      surfaceContainer: Color(0xFFEAE6DB),
      surfaceContainerHigh: RunitColors.sandDeep,
      surfaceContainerHighest: Color(0xFFDDD7C8),
      outline: RunitColors.sandLine,
      outlineVariant: Color(0xFFE2DCCD),
      inverseSurface: RunitColors.cyprus,
      onInverseSurface: RunitColors.sand,
      shadow: Color(0xFF0B1F1C),
      scrim: Colors.black,
    );
  }

  static TextTheme _textTheme(TextTheme base, ColorScheme scheme) {
    final body = GoogleFonts.getTextTheme(bodyFont, base).apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );

    TextStyle display(TextStyle? style, {double? spacing}) => GoogleFonts.getFont(
          displayFont,
          textStyle: style?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: spacing,
            height: 1.05,
          ),
        );

    return body.copyWith(
      displayLarge: display(body.displayLarge, spacing: -2),
      displayMedium: display(body.displayMedium, spacing: -1.5),
      displaySmall: display(body.displaySmall, spacing: -1.2),
      headlineLarge: display(body.headlineLarge, spacing: -1),
      headlineMedium: display(body.headlineMedium, spacing: -0.8),
      headlineSmall: display(body.headlineSmall, spacing: -0.5),
      titleLarge: body.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: body.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: body.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
    );
  }

  static ThemeData _build(Brightness brightness) {
    final scheme = _scheme(brightness);
    final base = ThemeData(brightness: brightness, useMaterial3: true);
    final text = _textTheme(base.textTheme, scheme);
    final isDark = brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      textTheme: text,
      splashFactory: InkSparkle.splashFactory,
      extensions: [isDark ? RunitStatusColors.dark : RunitStatusColors.light],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: RunitPageTransitionsBuilder(),
          TargetPlatform.iOS: RunitPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: const StadiumBorder(),
          textStyle: text.labelLarge?.copyWith(fontSize: 16),
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: const StadiumBorder(),
          textStyle: text.labelLarge?.copyWith(fontSize: 16),
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline, width: 1.2),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: text.labelLarge,
          foregroundColor: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: Corners.card,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
          fontWeight: FontWeight.w600,
        ),
        shape: const StadiumBorder(),
      ),
    );
  }
}
