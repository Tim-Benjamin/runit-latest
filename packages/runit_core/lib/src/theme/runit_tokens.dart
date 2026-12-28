import 'package:flutter/widgets.dart';

/// Spacing scale (4-pt grid). Use these instead of magic numbers.
abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const xxxl = 48.0;

  /// Horizontal page gutter.
  static const gutter = 20.0;
}

/// Corner radii. RunIt is soft and pill-shaped, carried over from the
/// floating-pill navigation of the web app.
abstract final class Corners {
  static const sm = Radius.circular(10);
  static const md = Radius.circular(16);
  static const lg = Radius.circular(24);
  static const xl = Radius.circular(32);

  static const card = BorderRadius.all(lg);
  static const sheet = BorderRadius.vertical(top: xl);
  static const pill = BorderRadius.all(Radius.circular(999));
}
