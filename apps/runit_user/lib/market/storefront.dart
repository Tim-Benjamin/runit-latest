import 'package:flutter/material.dart';
import 'package:runit_core/runit_core.dart';

/// Awning colours. Each shop keeps the same one everywhere in the app.
const _awnings = [
  Color(0xFFE0533F),
  Color(0xFF2F4BB5),
  Color(0xFF00806B),
  Color(0xFFC9821A),
  Color(0xFF8A3FA0),
  Color(0xFFB5305A),
];

Color shopColor(String shopId) =>
    _awnings[shopId.codeUnits.fold<int>(0, (h, c) => (h * 31 + c) & 0x3fffffff) % _awnings.length];

/// The same colour, light enough to sit behind an icon or a photo.
Color shopTint(String shopId) => Color.lerp(shopColor(shopId), Colors.white, 0.76)!;

/// Striped shop awning that unrolls once, when it first appears.
class Awning extends StatefulWidget {
  const Awning({super.key, required this.color, required this.height, this.delay = Duration.zero, this.stripes = 8});

  final Color color;
  final double height;
  final Duration delay;
  final int stripes;

  @override
  State<Awning> createState() => _AwningState();
}

class _AwningState extends State<Awning> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 550));

  /// Drops a little too far, then pulls back up.
  late final Animation<double> _roll = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.12, end: 1.12).chain(CurveTween(curve: _ease)), weight: 60),
    TweenSequenceItem(tween: Tween(begin: 1.12, end: 1.0).chain(CurveTween(curve: _ease)), weight: 40),
  ]).animate(_c);
  static const _ease = Cubic(0.2, 0.8, 0.3, 1);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!Motion.of(context).decorative) {
      _c.value = 1;
      return;
    }
    Future<void>.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: double.infinity,
        height: widget.height,
        child: CustomPaint(
          painter: _AwningPainter(
            color: widget.color,
            stripes: widget.stripes,
            roll: _roll,
          ),
        ),
      ),
    );
  }
}

class _AwningPainter extends CustomPainter {
  _AwningPainter({required this.color, required this.stripes, required this.roll}) : super(repaint: roll);

  final Color color;
  final int stripes;
  final Animation<double> roll;

  @override
  void paint(Canvas canvas, Size size) {
    // Never fully rolled up, so there's always an edge to unroll from.
    final h = size.height * roll.value;
    final w = size.width / stripes;
    final r = Radius.circular(w / 2);
    final paint = Paint();
    for (var i = 0; i < stripes; i++) {
      paint.color = i.isEven ? color : Colors.white;
      canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTWH(i * w, 0, w, h), bottomLeft: r, bottomRight: r),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_AwningPainter old) => old.color != color || old.stripes != stripes || old.roll != roll;
}

/// Metal shutter that rolls down over a closed shop's window.
class Shutter extends StatelessWidget {
  const Shutter({super.key, this.label = 'Closed'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Motion.of(context).decorativeDuration(const Duration(milliseconds: 620)),
        curve: MotionTokens.emphasizedCurve,
        builder: (_, v, child) => FractionalTranslation(translation: Offset(0, v - 1), child: child),
        child: CustomPaint(
          painter: const _ShutterPainter(),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: RunitColors.ink, borderRadius: BorderRadius.circular(6)),
              child: Text(
                label,
                style: const TextStyle(color: RunitColors.sand, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShutterPainter extends CustomPainter {
  const _ShutterPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFB9BDB8));
    final line = Paint()
      ..color = const Color(0xFF9BA19C)
      ..strokeWidth = 2;
    for (var y = 10.0; y < size.height; y += 11) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_ShutterPainter old) => false;
}

/// What's in the window: the shop's cover photo, or its icon on its colour.
class ShopWindow extends StatelessWidget {
  const ShopWindow({super.key, required this.shop, required this.photo, this.iconSize = 44});

  final Shop shop;

  /// Builds the cover photo (kept out of here so this file stays drawing only).
  final Widget Function(String url) photo;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final url = shop.coverUrl;
    if (url != null && url.isNotEmpty) return photo(url);
    return ColoredBox(
      color: shopTint(shop.id),
      child: Center(child: Icon(shop.kind.icon, size: iconSize, color: shopColor(shop.id))),
    );
  }
}
