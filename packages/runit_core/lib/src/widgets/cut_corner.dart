import 'package:flutter/material.dart';

/// Rounded card with its bottom right corner cut away in a smooth step,
/// leaving room for a round button of about [cut] pixels.
class CutCornerBorder extends ShapeBorder {
  const CutCornerBorder({required this.cut, this.radius = 22, this.bend = 14, this.side = BorderSide.none});

  final double cut;

  /// The card's own corners.
  final double radius;

  /// The three small curves of the step.
  final double bend;
  final BorderSide side;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  Path _path(Rect r) {
    final x = r.right - cut, y = r.bottom - cut;
    return Path()
      ..moveTo(r.left, r.top + radius)
      ..quadraticBezierTo(r.left, r.top, r.left + radius, r.top)
      ..lineTo(r.right - radius, r.top)
      ..quadraticBezierTo(r.right, r.top, r.right, r.top + radius)
      ..lineTo(r.right, y - bend)
      ..quadraticBezierTo(r.right, y, r.right - bend, y)
      ..lineTo(x + bend, y)
      ..quadraticBezierTo(x, y, x, y + bend)
      ..lineTo(x, r.bottom - bend)
      ..quadraticBezierTo(x, r.bottom, x - bend, r.bottom)
      ..lineTo(r.left + radius, r.bottom)
      ..quadraticBezierTo(r.left, r.bottom, r.left, r.bottom - radius)
      ..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect.deflate(side.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(_path(rect.deflate(side.width / 2)), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) =>
      CutCornerBorder(cut: cut * t, radius: radius * t, bend: bend * t, side: side.scale(t));
}
