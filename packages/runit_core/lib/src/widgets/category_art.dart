import 'package:flutter/material.dart';

import '../data/market.dart';
import '../data/order_models.dart';

/// Colourful drawing of an order category, for plain cards.
///
/// These are drawn from the shapes below rather than image files: sharp at any
/// size and next to nothing to download.
class CategoryArt extends StatelessWidget {
  const CategoryArt({super.key, required this.category, required this.size});

  final OrderCategory category;
  final double size;

  @override
  Widget build(BuildContext context) => _Drawing(switch (category) {
        OrderCategory.food => _food,
        OrderCategory.groceries => _groceries,
        OrderCategory.gas => _gas,
        OrderCategory.parcel => _parcel,
        OrderCategory.shop => _shop,
      }, size: Size.square(size));
}

/// The same for a kind of shop. Null is "All".
class ShopKindArt extends StatelessWidget {
  const ShopKindArt({super.key, required this.kind, required this.size});

  final ShopKind? kind;
  final double size;

  @override
  Widget build(BuildContext context) => _Drawing(switch (kind) {
        null => _shop,
        ShopKind.food => _food,
        ShopKind.printing => _printing,
        ShopKind.gadgets => _gadgets,
        ShopKind.groceries => _groceries,
        ShopKind.fashion => _fashion,
        ShopKind.beauty => _beauty,
        ShopKind.stationery => _stationery,
        ShopKind.services => _services,
        ShopKind.other => _other,
      }, size: Size.square(size));
}

/// A runner on a bicycle, facing right. The box on the back is left to the
/// caller, so it can carry something.
class RiderArt extends StatelessWidget {
  const RiderArt({super.key});

  static const size = Size(84, 62);

  /// Middles of the two wheels.
  static const wheels = [Offset(20, 50), Offset(66, 50)];

  @override
  Widget build(BuildContext context) => const _Drawing(_rider, size: size, sheet: size);
}

class _Drawing extends StatelessWidget {
  const _Drawing(this.shapes, {required this.size, this.sheet = const Size(100, 100)});

  final List<_Shape> shapes;
  final Size size;
  final Size sheet;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(size: size, painter: _DrawingPainter(shapes, sheet)),
        ),
      );
}

class _DrawingPainter extends CustomPainter {
  const _DrawingPainter(this.shapes, this.sheet);

  final List<_Shape> shapes;
  final Size sheet;

  /// Each drawing's paths are worked out once.
  static final _cache = <List<_Shape>, List<(Paint, Path)>>{};

  @override
  void paint(Canvas canvas, Size size) {
    final ready = _cache[shapes] ??= [for (final s in shapes) (s.paint, parseArtPath(s.path))];
    canvas.scale(size.width / sheet.width, size.height / sheet.height);
    for (final (paint, path) in ready) {
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_DrawingPainter old) => old.shapes != shapes;
}

/// Reads the small part of SVG path syntax used here: M, L, Q, C and Z, each
/// written out in full with absolute numbers.
@visibleForTesting
Path parseArtPath(String source) {
  final path = Path();
  for (final m in RegExp('([MLQCZ])([^MLQCZ]*)').allMatches(source)) {
    final n = [for (final v in m[2]!.trim().split(' ')) if (v.isNotEmpty) double.parse(v)];
    switch (m[1]) {
      case 'M':
        path.moveTo(n[0], n[1]);
      case 'L':
        path.lineTo(n[0], n[1]);
      case 'Q':
        path.quadraticBezierTo(n[0], n[1], n[2], n[3]);
      case 'C':
        path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5]);
      default:
        path.close();
    }
  }
  return path;
}

class _Shape {
  const _Shape(this.color, this.path, {this.line = 0});

  final int color;
  final String path;

  /// Above zero: a line this wide instead of a filled shape.
  final double line;

  Paint get paint {
    final p = Paint()
      ..color = Color(color)
      ..isAntiAlias = true;
    if (line > 0) {
      p
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = line;
    }
    return p;
  }
}

// Each on a 100 × 100 sheet, back to front.

const _food = [
  _Shape(0x1F12201E, 'M84 91C84 93.8 68.8 96 50 96C31.2 96 16 93.8 16 91C16 88.2 31.2 86 50 86C68.8 86 84 88.2 84 91Z'),
  _Shape(0xFFE8671C, 'M12 50C14 30 32 19 50 19C70 19 86 31 88 50Z'),
  _Shape(0xFFF68B3D, 'M18 47C22 33 34 24 48 23C38 29 30 36 27 48Z'),
  _Shape(
    0xFFFFC27A,
    'M43.3 27.7C43.6 28.3 42.8 29.3 41.6 30C40.4 30.8 39.1 30.9 38.7 30.3C38.4 29.7 39.2 28.7 40.4 28'
    'C41.6 27.2 42.9 27.1 43.3 27.7ZM37.4 37.9C37.2 38.5 35.9 38.6 34.6 38.1C33.2 37.6 32.3 36.7 32.6 36.1'
    'C32.8 35.5 34.1 35.4 35.4 35.9C36.8 36.4 37.7 37.3 37.4 37.9ZM49 35.7C48.6 36.2 47.3 35.8 46.2 34.9'
    'C45.1 34 44.6 32.8 45 32.3C45.4 31.8 46.7 32.2 47.8 33.1C48.9 34 49.4 35.2 49 35.7ZM46.4 42.1'
    'C46.7 42.7 45.8 43.6 44.4 44.1C43.1 44.6 41.8 44.5 41.6 43.9C41.3 43.3 42.2 42.4 43.6 41.9'
    'C44.9 41.4 46.2 41.5 46.4 42.1Z',
  ),
  _Shape(0xFF2E9E5B, 'M20 50C16 40 20 31 27 29C34 36 34 44 30 50Z'),
  _Shape(0xFF6CCB87, 'M24 50C22 43 23 36 27 32C28 38 28 44 26 50Z'),
  _Shape(
    0xFFF7C948,
    'M48.8 45.1C49.6 48.3 46.7 51.8 42.5 52.8C38.2 53.9 34 52.2 33.2 48.9C32.4 45.7 35.3 42.2 39.5 41.2'
    'C43.8 40.1 48 41.8 48.8 45.1Z',
  ),
  _Shape(
    0xFFFFE28A,
    'M45.9 44.8C46.3 46.6 44.5 48.6 41.8 49.3C39.1 50 36.6 49 36.1 47.2C35.7 45.4 37.5 43.4 40.2 42.7'
    'C42.9 42 45.4 43 45.9 44.8Z',
  ),
  _Shape(
    0xFFEBCF9B,
    'M76 24L84 13L88 16L80 27ZM87.6 12.5C87.6 14.5 86 16.1 84 16.1C82 16.1 80.4 14.5 80.4 12.5'
    'C80.4 10.5 82 8.9 84 8.9C86 8.9 87.6 10.5 87.6 12.5ZM92.1 16C92.1 18 90.5 19.6 88.5 19.6'
    'C86.5 19.6 84.9 18 84.9 16C84.9 14 86.5 12.4 88.5 12.4C90.5 12.4 92.1 14 92.1 16Z',
  ),
  _Shape(0xFF7A3A14, 'M50 45C48 31 58 22 70 22C80 22 84 30 81 38C78 47 70 51 60 51C54 51 51 49 50 45Z'),
  _Shape(0xFFB8622A, 'M54 41C54 32 61 26 70 26C75 26 77 29 75 32C68 31 60 34 54 41Z'),
  _Shape(0xFF00806B, 'M7 48L93 48C93 72 76 88 50 88C24 88 7 72 7 48Z'),
  _Shape(0xFF00665A, 'M68 85C82 80 93 67 93 48L82 48C82 65 78 78 68 85Z'),
  _Shape(
    0xFF00C9A7,
    'M8.7 45L91.3 45Q95 45 95 48.7L95 48.8Q95 52.5 91.3 52.5L8.7 52.5Q5 52.5 5 48.8L5 48.7Q5 45 8.7 45Z',
  ),
  _Shape(0xFFFFE28A, 'M22 66L28 60L34 66L28 72ZM44 68L50 62L56 68L50 74ZM66 66L72 60L78 66L72 72Z'),
];

const _groceries = [
  _Shape(0x1F12201E, 'M86 91C86 93.8 69.9 96 50 96C30.1 96 14 93.8 14 91C14 88.2 30.1 86 50 86C69.9 86 86 88.2 86 91Z'),
  _Shape(0xFFC27E12, 'M24 52C24 6 76 6 76 52', line: 4.5),
  _Shape(0xFFDCE8FF, 'M55 22L73 22L73 54L55 54Z'),
  _Shape(0xFFFFFFFF, 'M55 22L66 22L66 54L55 54Z'),
  _Shape(0xFF2F6FDB, 'M55 33L73 33L73 43L55 43Z'),
  _Shape(0xFF2F6FDB, 'M55 22L59 14L70 14L73 22Z'),
  _Shape(0xFFC9782E, 'M20 54C15 36 21 23 31 21C43 20 50 32 47 54Z'),
  _Shape(0xFFE9A95C, 'M24 51C20 37 24 27 31 25C38 25 42 34 41 51Z'),
  _Shape(0xFFC9782E, 'M27 34L37 30L38 33L28 37ZM26 43L39 38L40 41L27 46Z'),
  _Shape(0xFF2E9E5B, 'M44 52C40 38 45 29 50 25C56 32 57 42 54 52Z'),
  _Shape(0xFF6CCB87, 'M48 52C46 42 48 34 50 30C52 38 52 45 51 52Z'),
  _Shape(0xFFE2452F, 'M84 49C84 55.1 79.1 60 73 60C66.9 60 62 55.1 62 49C62 42.9 66.9 38 73 38C79.1 38 84 42.9 84 49Z'),
  _Shape(
    0xFFF47C63,
    'M71.8 43C72.5 44.1 71.9 45.9 70.4 47C68.8 48 67 48 66.2 47C65.5 45.9 66.1 44.1 67.6 43'
    'C69.2 42 71 42 71.8 43Z',
  ),
  _Shape(0xFF2E9E5B, 'M73 40L68 36L73 37L75 33L76 37L81 37L76 40Z'),
  _Shape(0xFFF2B233, 'M12 52L88 52L80 84Q79 88 75 88L25 88Q21 88 20 84Z'),
  _Shape(0xFFDB951B, 'M74 52L88 52L80 84Q79 88 75 88L67 88Z'),
  _Shape(
    0xFFB87410,
    'M30 61L30 61Q33 61 33 64L33 77Q33 80 30 80L30 80Q27 80 27 77L27 64Q27 61 30 61ZM44 61L44 61Q47 61 47 64'
    'L47 77Q47 80 44 80L44 80Q41 80 41 77L41 64Q41 61 44 61ZM58 61L58 61Q61 61 61 64L61 77Q61 80 58 80L58 80'
    'Q55 80 55 77L55 64Q55 61 58 61ZM72 61L72 61Q75 61 75 64L75 77Q75 80 72 80L72 80Q69 80 69 77L69 64'
    'Q69 61 72 61Z',
  ),
  _Shape(0xFFFFD46B, 'M12.5 47L87.5 47Q92 47 92 51.5L92 51.5Q92 56 87.5 56L12.5 56Q8 56 8 51.5L8 51.5Q8 47 12.5 47Z'),
];

const _gas = [
  _Shape(
    0x1F12201E,
    'M78 93C78 95.5 65.5 97.5 50 97.5C34.5 97.5 22 95.5 22 93C22 90.5 34.5 88.5 50 88.5'
    'C65.5 88.5 78 90.5 78 93Z',
  ),
  _Shape(0xFF4A5754, 'M36 32L36 13Q36 9 40 9L60 9Q64 9 64 13L64 32L57 32L57 17L43 17L43 32Z'),
  _Shape(0xFFF2B233, 'M48 20L52 20Q54 20 54 22L54 28Q54 30 52 30L48 30Q46 30 46 28L46 22Q46 20 48 20Z'),
  _Shape(
    0xFFFFD46B,
    'M44.5 18L55.5 18Q58 18 58 20.5L58 20.5Q58 23 55.5 23L44.5 23Q42 23 42 20.5L42 20.5Q42 18 44.5 18Z',
  ),
  _Shape(0xFF8E2415, 'M33 84L67 84Q70 84 70 87L70 90Q70 93 67 93L33 93Q30 93 30 90L30 87Q30 84 33 84Z'),
  _Shape(0xFFE2452F, 'M24 46C24 34 34 28 50 28C66 28 76 34 76 46L76 78C76 86 70 89 62 89L38 89C30 89 24 86 24 78Z'),
  _Shape(0xFFB93222, 'M62 30C71 32 76 38 76 46L76 78C76 86 70 89 62 89C66 86 67 82 67 76L67 46C67 39 66 34 62 30Z'),
  _Shape(0xFFF68A76, 'M30 46C30 41 33 37 38 35C35 39 35 43 35 48L35 74C35 77 30 77 30 74Z'),
  _Shape(0xFFFFFFFF, 'M65 60C65 68.3 58.3 75 50 75C41.7 75 35 68.3 35 60C35 51.7 41.7 45 50 45C58.3 45 65 51.7 65 60Z'),
  _Shape(
    0xFFF0782A,
    'M50 47C52 53 60 56 60 63C60 69 56 72 50 72C44 72 40 69 40 63C40 59 42 57 44 54C45 57 46 58 47 58'
    'C48 54 48 51 50 47Z',
  ),
  _Shape(0xFFFFD046, 'M50 59C52 62 55 63 55 67C55 70 53 72 50 72C47 72 45 70 45 67C45 64 49 63 50 59Z'),
];

const _parcel = [
  _Shape(
    0x1F12201E,
    'M84 93C84 95.5 68.8 97.5 50 97.5C31.2 97.5 16 95.5 16 93C16 90.5 31.2 88.5 50 88.5'
    'C68.8 88.5 84 90.5 84 93Z',
  ),
  _Shape(0xFFD99A45, 'M14 45L50 60L50 94L14 78Z'),
  _Shape(0xFFB0701F, 'M86 45L50 60L50 94L86 78Z'),
  _Shape(0xFFF3C983, 'M14 45L50 31L86 45L50 60Z'),
  _Shape(0xFF2F4BB5, 'M29 39L65 54L65 65L57 68.5L57 57L21 42.3Z'),
  _Shape(0xFF6C8CFF, 'M29 39L65 54L57 57L21 42.3Z'),
  _Shape(0xFFFFFFFF, 'M20 58L36 65L36 75L20 68Z'),
  _Shape(0xFFC9CFCC, 'M23 62.5L33 67L33 68.8L23 64.3ZM23 66L30 69.2L30 71L23 67.8Z'),
  _Shape(
    0xFF0A5C50,
    'M57 45C57 46.3 53.9 47.4 50 47.4C46.1 47.4 43 46.3 43 45C43 43.7 46.1 42.6 50 42.6'
    'C53.9 42.6 57 43.7 57 45Z',
  ),
  _Shape(0xFF00A88B, 'M50 45C40 32 35 26 35 19C35 10 42 4 50 4C58 4 65 10 65 19C65 26 60 32 50 45Z'),
  _Shape(0xFF00C9A7, 'M50 7C43 7 38 12 38 19C38 23 40 27 43 32C41 22 44 13 52 7Z'),
  _Shape(0xFFFFFFFF, 'M56 19C56 22.3 53.3 25 50 25C46.7 25 44 22.3 44 19C44 15.7 46.7 13 50 13C53.3 13 56 15.7 56 19Z'),
];

const _shop = [
  _Shape(0x1F12201E, 'M86 91C86 93.8 69.9 96 50 96C30.1 96 14 93.8 14 91C14 88.2 30.1 86 50 86C69.9 86 86 88.2 86 91Z'),
  _Shape(0xFFFFF6E3, 'M20 38L80 38Q84 38 84 42L84 85Q84 89 80 89L20 89Q16 89 16 85L16 42Q16 38 20 38Z'),
  _Shape(0xFF00806B, 'M59 54L72 54Q75 54 75 57L75 86Q75 89 72 89L59 89Q56 89 56 86L56 57Q56 54 59 54Z'),
  _Shape(
    0xFFFFD46B,
    'M71.8 72C71.8 73 71 73.8 70 73.8C69 73.8 68.2 73 68.2 72C68.2 71 69 70.2 70 70.2C71 70.2 71.8 71 71.8 72'
    'Z',
  ),
  _Shape(0xFF6C8CFF, 'M27 54L46 54Q49 54 49 57L49 72Q49 75 46 75L27 75Q24 75 24 72L24 57Q24 54 27 54Z'),
  _Shape(0xFFB5C6FF, 'M27 72L41 57L46 57L31 72Z'),
  _Shape(
    0xFFE2452F,
    'M18 14L31 14L28 42Q28 49 20 49Q11 49 11 42ZM43 14L57 14L58 42Q57 49 50 49Q43 49 42 42ZM69 14L82 14L89 42'
    'Q89 49 80 49Q73 49 73 42Z',
  ),
  _Shape(0xFFFFFFFF, 'M31 14L43 14L42 42Q42 49 35 49Q28 49 28 42ZM57 14L69 14L73 42Q73 49 65 49Q58 49 58 42Z'),
  _Shape(0xFFB93222, 'M19 10L81 10Q84 10 84 13L84 13Q84 16 81 16L19 16Q16 16 16 13L16 13Q16 10 19 10Z'),
];

const _printing = [
  _Shape(0x1F12201E, 'M86 91C86 93.8 69.9 96 50 96C30.1 96 14 93.8 14 91C14 88.2 30.1 86 50 86C69.9 86 86 88.2 86 91Z'),
  _Shape(0xFFFFFFFF, 'M28 10L66 10L74 18L74 44L28 44Z'),
  _Shape(0xFFC9D4FF, 'M66 10L74 18L66 18Z'),
  _Shape(
    0xFF6C8CFF,
    'M37 18L55 18Q57 18 57 20L57 20Q57 22 55 22L37 22Q35 22 35 20L35 20Q35 18 37 18ZM37 26L63 26Q65 26 65 28'
    'L65 28Q65 30 63 30L37 30Q35 30 35 28L35 28Q35 26 37 26Z',
  ),
  _Shape(0xFF8A3FA0, 'M19 38L81 38Q90 38 90 47L90 67Q90 76 81 76L19 76Q10 76 10 67L10 47Q10 38 19 38Z'),
  _Shape(0xFF6B2C80, 'M10 60L90 60L90 67Q90 76 81 76L19 76Q10 76 10 67Z'),
  _Shape(
    0xFF00C9A7,
    'M82.6 49C82.6 51 81 52.6 79 52.6C77 52.6 75.4 51 75.4 49C75.4 47 77 45.4 79 45.4C81 45.4 82.6 47 82.6 49'
    'Z',
  ),
  _Shape(
    0xFFFFD046,
    'M72.6 49C72.6 51 71 52.6 69 52.6C67 52.6 65.4 51 65.4 49C65.4 47 67 45.4 69 45.4C71 45.4 72.6 47 72.6 49'
    'Z',
  ),
  _Shape(0xFFFFFFFF, 'M25 64L75 64L79 89L21 89Z'),
  _Shape(0xFFE2452F, 'M34 70L50 70Q52 70 52 72L52 72.5Q52 74.5 50 74.5L34 74.5Q32 74.5 32 72.5L32 72Q32 70 34 70Z'),
  _Shape(0xFFF2B233, 'M33 78L67 78Q69 78 69 80L69 80.5Q69 82.5 67 82.5L33 82.5Q31 82.5 31 80.5L31 80Q31 78 33 78Z'),
];

const _gadgets = [
  _Shape(
    0x1F12201E,
    'M82 92C82 94.5 67.7 96.5 50 96.5C32.3 96.5 18 94.5 18 92C18 89.5 32.3 87.5 50 87.5'
    'C67.7 87.5 82 89.5 82 92Z',
  ),
  _Shape(0xFF3B4A48, 'M20 58C20 4 80 4 80 58', line: 8),
  _Shape(0xFF6A7B78, 'M24 40C30 18 50 15 60 19', line: 2.5),
  _Shape(0xFFE8671C, 'M18 49L22 49Q31 49 31 58L31 77Q31 86 22 86L18 86Q9 86 9 77L9 58Q9 49 18 49Z'),
  _Shape(0xFFE8671C, 'M78 49L82 49Q91 49 91 58L91 77Q91 86 82 86L78 86Q69 86 69 77L69 58Q69 49 78 49Z'),
  _Shape(
    0xFFF9A05F,
    'M15.5 54L15.5 54Q18 54 18 56.5L18 75.5Q18 78 15.5 78L15.5 78Q13 78 13 75.5L13 56.5Q13 54 15.5 54Z'
    'M75.5 54L75.5 54Q78 54 78 56.5L78 75.5Q78 78 75.5 78L75.5 78Q73 78 73 75.5L73 56.5Q73 54 75.5 54Z',
  ),
  _Shape(
    0xFF3B4A48,
    'M31.5 52L31.5 52Q36 52 36 56.5L36 78.5Q36 83 31.5 83L31.5 83Q27 83 27 78.5L27 56.5Q27 52 31.5 52Z'
    'M68.5 52L68.5 52Q73 52 73 56.5L73 78.5Q73 83 68.5 83L68.5 83Q64 83 64 78.5L64 56.5Q64 52 68.5 52Z',
  ),
];

const _fashion = [
  _Shape(0x1F12201E, 'M80 91C80 93.8 66.6 96 50 96C33.4 96 20 93.8 20 91C20 88.2 33.4 86 50 86C66.6 86 80 88.2 80 91Z'),
  _Shape(
    0xFF2F4BB5,
    'M33 17L43 13Q50 23 57 13L67 17L91 35L79 50L71 44L71 85Q71 88 68 88L32 88Q29 88 29 85L29 44L21 50L9 35Z',
  ),
  _Shape(0xFF1F3485, 'M71 44L71 85Q71 88 68 88L60 88Q64 70 62 40Z'),
  _Shape(0xFF6C8CFF, 'M43 13Q50 23 57 13L61 15Q50 31 39 15Z'),
  _Shape(0xFFFFD046, 'M50 42L54 51L63 52L56 58L58 67L50 62L42 67L44 58L37 52L46 51Z'),
];

const _beauty = [
  _Shape(0x1F12201E, 'M84 91C84 93.8 68.8 96 50 96C31.2 96 16 93.8 16 91C16 88.2 31.2 86 50 86C68.8 86 84 88.2 84 91Z'),
  _Shape(0xFFFF9DB4, 'M24 40L42 40Q50 40 50 48L50 80Q50 88 42 88L24 88Q16 88 16 80L16 48Q16 40 24 40Z'),
  _Shape(0xFFF47C98, 'M40 40L42 40Q50 40 50 48L50 80Q50 88 42 88L38 88Q42 84 42 76L42 46Q42 42 40 40Z'),
  _Shape(0xFFFFFFFF, 'M26 54L40 54Q44 54 44 58L44 66Q44 70 40 70L26 70Q22 70 22 66L22 58Q22 54 26 54Z'),
  _Shape(
    0xFFE2452F,
    'M37.5 62C37.5 64.5 35.5 66.5 33 66.5C30.5 66.5 28.5 64.5 28.5 62C28.5 59.5 30.5 57.5 33 57.5'
    'C35.5 57.5 37.5 59.5 37.5 62Z',
  ),
  _Shape(0xFF3B4A48, 'M30 20L36 20Q40 20 40 24L40 37Q40 41 36 41L30 41Q26 41 26 37L26 24Q26 20 30 20Z'),
  _Shape(
    0xFF6A7B78,
    'M29.5 23L29.5 23Q31 23 31 24.5L31 35.5Q31 37 29.5 37L29.5 37Q28 37 28 35.5L28 24.5Q28 23 29.5 23Z',
  ),
  _Shape(0xFF2F4BB5, 'M62 58L78 58Q82 58 82 62L82 84Q82 88 78 88L62 88Q58 88 58 84L58 62Q58 58 62 58Z'),
  _Shape(0xFF1F3485, 'M75 58L78 58Q82 58 82 62L82 84Q82 88 78 88L73 88Q76 86 76 82L76 60Z'),
  _Shape(
    0xFFFFD046,
    'M63.5 46L76.5 46Q79 46 79 48.5L79 57.5Q79 60 76.5 60L63.5 60Q61 60 61 57.5L61 48.5Q61 46 63.5 46Z',
  ),
  _Shape(0xFFE2452F, 'M63 47L63 30Q64 21 77 18L77 47Z'),
  _Shape(0xFFF47C63, 'M66 45L66 31Q67 26 71 24L71 45Z'),
];

const _stationery = [
  _Shape(0x1F12201E, 'M86 91C86 93.8 69.9 96 50 96C30.1 96 14 93.8 14 91C14 88.2 30.1 86 50 86C69.9 86 86 88.2 86 91Z'),
  _Shape(0xFF2E9E5B, 'M22 20L60 20Q66 20 66 26L66 82Q66 88 60 88L22 88Q16 88 16 82L16 26Q16 20 22 20Z'),
  _Shape(0xFF1F7A44, 'M16 26Q16 20 22 20L27 20L27 88L22 88Q16 88 16 82Z'),
  _Shape(0xFFFFFFFF, 'M38 32L55 32Q58 32 58 35L58 43Q58 46 55 46L38 46Q35 46 35 43L35 35Q35 32 38 32Z'),
  _Shape(
    0xFF6CCB87,
    'M37 54L56 54Q58 54 58 56L58 56Q58 58 56 58L37 58Q35 58 35 56L35 56Q35 54 37 54ZM37 63L49 63Q51 63 51 65'
    'L51 65Q51 67 49 67L37 67Q35 67 35 65L35 65Q35 63 37 63Z',
  ),
  _Shape(0xFFF2B233, 'M67 24L83 24L83 72L75 88L67 72Z'),
  _Shape(0xFFFFD46B, 'M67 24L72.5 24L72.5 72L67 72Z'),
  _Shape(0xFFF6DDB4, 'M67 72L83 72L75 88Z'),
  _Shape(0xFF12201E, 'M72 82L78 82L75 88Z'),
  _Shape(
    0xFFF47C98,
    'M70.5 12L79.5 12Q83 12 83 15.5L83 18.5Q83 22 79.5 22L70.5 22Q67 22 67 18.5L67 15.5Q67 12 70.5 12Z',
  ),
  _Shape(0xFFC9CFCC, 'M67 20L83 20Q84 20 84 21L84 25Q84 26 83 26L67 26Q66 26 66 25L66 21Q66 20 67 20Z'),
];

const _services = [
  _Shape(0x1F12201E, 'M87 91C87 93.8 70.4 96 50 96C29.6 96 13 93.8 13 91C13 88.2 29.6 86 50 86C70.4 86 87 88.2 87 91Z'),
  _Shape(
    0xFF4A5754,
    'M36 44L36 34Q36 26 44 26L56 26Q64 26 64 34L64 44L57 44L57 35Q57 33 55 33L45 33Q43 33 43 35L43 44Z',
  ),
  _Shape(0xFFC9CFCC, 'M21 44L21 24C15 22 13 14 18 9L18 17L25 17L25 9C31 13 30 22 27 24L27 44Z'),
  _Shape(0xFFF2B233, 'M74 10L76 10Q80 10 80 14L80 26Q80 30 76 30L74 30Q70 30 70 26L70 14Q70 10 74 10Z'),
  _Shape(0xFFC9CFCC, 'M74 28L76 28Q77 28 77 29L77 45Q77 46 76 46L74 46Q73 46 73 45L73 29Q73 28 74 28Z'),
  _Shape(0xFFE2452F, 'M19 42L81 42Q88 42 88 49L88 81Q88 88 81 88L19 88Q12 88 12 81L12 49Q12 42 19 42Z'),
  _Shape(0xFFB93222, 'M12 62L88 62L88 81Q88 88 81 88L19 88Q12 88 12 81Z'),
  _Shape(0xFFF47C63, 'M19 46L55 46Q57 46 57 48L57 48Q57 50 55 50L19 50Q17 50 17 48L17 48Q17 46 19 46Z'),
  _Shape(0xFFFFD046, 'M45 55L55 55Q58 55 58 58L58 67Q58 70 55 70L45 70Q42 70 42 67L42 58Q42 55 45 55Z'),
  _Shape(
    0xFFB87410,
    'M48.5 60L51.5 60Q53 60 53 61.5L53 63.5Q53 65 51.5 65L48.5 65Q47 65 47 63.5L47 61.5Q47 60 48.5 60Z',
  ),
];

const _other = [
  _Shape(0x1F12201E, 'M82 91C82 93.8 67.7 96 50 96C32.3 96 18 93.8 18 91C18 88.2 32.3 86 50 86C67.7 86 82 88.2 82 91Z'),
  _Shape(0xFF0A5C50, 'M36 38C36 8 64 8 64 38', line: 5),
  _Shape(0xFF00A88B, 'M20 32L80 32L86 82Q86 88 80 88L20 88Q14 88 14 82Z'),
  _Shape(0xFF00806B, 'M70 32L80 32L86 82Q86 88 80 88L70 88Q75 86 74 80Z'),
  _Shape(0xFFFFD046, 'M50 74C36 65 32 58 32 52C32 44 44 42 50 50C56 42 68 44 68 52C68 58 64 65 50 74Z'),
  _Shape(
    0xFF0A5C50,
    'M39 40C39 41.7 37.7 43 36 43C34.3 43 33 41.7 33 40C33 38.3 34.3 37 36 37C37.7 37 39 38.3 39 40ZM67 40'
    'C67 41.7 65.7 43 64 43C62.3 43 61 41.7 61 40C61 38.3 62.3 37 64 37C65.7 37 67 38.3 67 40Z',
  ),
];

// On an 84 × 62 sheet.
const _rider = [
  _Shape(
    0xFF12201E,
    'M30 50C30 55.5 25.5 60 20 60C14.5 60 10 55.5 10 50C10 44.5 14.5 40 20 40C25.5 40 30 44.5 30 50Z',
    line: 3.5,
  ),
  _Shape(
    0xFF12201E,
    'M76 50C76 55.5 71.5 60 66 60C60.5 60 56 55.5 56 50C56 44.5 60.5 40 66 40C71.5 40 76 44.5 76 50Z',
    line: 3.5,
  ),
  _Shape(0xFF00A88B, 'M20 50L36 34L57 34L66 50M36 34L45 50L20 50M57 34L54 24L62 24', line: 4),
  _Shape(0xFF2F4BB5, 'M39 32L46 42L44 50', line: 6),
  _Shape(0xFFE8671C, 'M39 30L43 16L54 25', line: 8),
  _Shape(
    0xFF7A4524,
    'M53 8.5C53 11.8 50.3 14.5 47 14.5C43.7 14.5 41 11.8 41 8.5C41 5.2 43.7 2.5 47 2.5C50.3 2.5 53 5.2 53 8.5'
    'Z',
  ),
  _Shape(0xFF00C9A7, 'M40 7Q41 0 48 0Q55 1 55 7Z'),
];
