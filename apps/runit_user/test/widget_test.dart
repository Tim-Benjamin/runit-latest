import 'package:flutter_test/flutter_test.dart';
import 'package:runit_core/runit_core.dart';
import 'package:runit_user/router.dart';

void main() {
  test('auth links carry the mode', () {
    expect(UserRoutes.authFor(AuthMode.signUp), '/auth?mode=signup');
    expect(UserRoutes.authFor(AuthMode.signIn), '/auth?mode=signin');
  });

  test('verify link carries the email', () {
    expect(UserRoutes.verifyEmailFor('ama@ucc.edu.gh'), '/verify-email?email=ama%40ucc.edu.gh');
  });

  test('home is not reachable signed out', () {
    expect(UserRoutes.public.contains(UserRoutes.home), isFalse);
  });
}
