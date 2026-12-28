import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Four-colour "G" drawn in code. Placeholder: before release, swap in the
/// official asset from Google's sign-in branding guidelines.
class GoogleMark extends StatelessWidget {
  const GoogleMark({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: size, child: const CustomPaint(painter: _GPainter()));
}

class _GPainter extends CustomPainter {
  const _GPainter();

  static const _blue = Color(0xFF4285F4);
  static const _green = Color(0xFF34A853);
  static const _yellow = Color(0xFFFBBC05);
  static const _red = Color(0xFFEA4335);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.2;
    final rect = Rect.fromLTWH(w / 2, w / 2, size.width - w, size.height - w);
    double rad(double deg) => deg * math.pi / 180;
    Paint stroke(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;

    canvas
      ..drawArc(rect, rad(0), rad(45), false, stroke(_blue))
      ..drawArc(rect, rad(45), rad(90), false, stroke(_green))
      ..drawArc(rect, rad(135), rad(80), false, stroke(_yellow))
      ..drawArc(rect, rad(215), rad(100), false, stroke(_red))
      ..drawRect(
        Rect.fromLTRB(size.width / 2, size.height / 2 - w / 2, size.width, size.height / 2 + w / 2),
        Paint()..color = _blue,
      );
  }

  @override
  bool shouldRepaint(_GPainter oldDelegate) => false;
}
