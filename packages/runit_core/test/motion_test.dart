import 'package:flutter_test/flutter_test.dart';
import 'package:runit_core/runit_core.dart';

void main() {
  test('essential motion scales with the level', () {
    const designed = Duration(milliseconds: 500);
    expect(const Motion(MotionLevel.full).essential(designed), designed);
    expect(
      const Motion(MotionLevel.reduced).essential(designed),
      const Duration(milliseconds: 300),
    );
    expect(const Motion(MotionLevel.off).essential(designed), Duration.zero);
  });

  test('decorative motion only runs on full', () {
    expect(const Motion(MotionLevel.full).decorative, isTrue);
    expect(const Motion(MotionLevel.reduced).decorative, isFalse);
    expect(const Motion(MotionLevel.off).decorative, isFalse);
  });
}
