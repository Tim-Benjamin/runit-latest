import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runit_core/runit_core.dart';

void main() {
  testWidgets('every category and kind of shop has a drawing', (tester) async {
    final all = <Widget>[
      for (final c in OrderCategory.values) CategoryArt(category: c, size: 80),
      for (final k in [null, ...ShopKind.values]) ShopKindArt(kind: k, size: 80),
      const RiderArt(),
    ];
    for (final art in all) {
      await tester.pumpWidget(Center(child: art));
      expect(tester.takeException(), isNull, reason: '$art');
    }
  });

  test('the cut corner is really cut away', () {
    final path = const CutCornerBorder(cut: 46).getOuterPath(const Rect.fromLTWH(0, 0, 160, 140));
    expect(path.contains(const Offset(80, 70)), isTrue);
    expect(path.contains(const Offset(150, 20)), isTrue);
    expect(path.contains(const Offset(140, 120)), isFalse);
  });
}
