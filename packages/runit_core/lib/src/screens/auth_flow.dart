import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../config/app_kind.dart';
import '../data/friendly_error.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import '../widgets/runit_button.dart' show ActionCancelled;
import 'auth_screen.dart';

/// [RunitAuthScreen] connected to Supabase Auth. Both apps use this.
///
/// * email + password sign in / sign up;
/// * Google (native account picker);
/// * sends people to [onVerifyEmail] when their address needs confirming,
///   and to [onResetPassword] from "Forgot password?".
///
/// After a success it waits for the button's check-mark animation, then
/// calls [onSignedIn].
class RunitAuthFlow extends ConsumerWidget {
  const RunitAuthFlow({
    super.key,
    required this.initialMode,
    required this.onBack,
    required this.onSignedIn,
    required this.onVerifyEmail,
    required this.onResetPassword,
    this.signUpTitle = 'Create your\naccount',
    this.signUpSubtitle = 'It takes less than a minute.',
  });

  final AuthMode initialMode;
  final VoidCallback onBack;
  final VoidCallback onSignedIn;
  final ValueChanged<String> onVerifyEmail;
  final VoidCallback onResetPassword;
  final String signUpTitle;
  final String signUpSubtitle;

  static const _afterSuccess = Duration(milliseconds: 1050);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void snack(String message) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }

    void afterAnimation(VoidCallback next) {
      Future<void>.delayed(_afterSuccess, () {
        if (context.mounted) next();
      });
    }

    return RunitAuthScreen(
      initialMode: initialMode,
      signUpTitle: signUpTitle,
      signUpSubtitle: signUpSubtitle,
      onBack: onBack,
      onForgotPassword: onResetPassword,
      onSubmit: (mode, data) async {
        final auth = ref.read(authRepositoryProvider);
        try {
          if (mode == AuthMode.signIn) {
            await auth.signIn(email: data.email, password: data.password);
            afterAnimation(onSignedIn);
            return;
          }
          final outcome = await auth.signUp(
            name: data.name ?? '',
            email: data.email,
            password: data.password,
            app: ref.read(appKindProvider),
          );
          afterAnimation(
            outcome == SignUpOutcome.signedIn ? onSignedIn : () => onVerifyEmail(data.email),
          );
        } on AuthException catch (e) {
          // Account exists but was never confirmed: send a fresh code and
          // take them to the code screen instead of showing an error.
          if (e.code == 'email_not_confirmed') {
            try {
              await auth.resendSignUpCode(data.email);
            } catch (_) {}
            onVerifyEmail(data.email);
            throw const ActionCancelled();
          }
          snack(friendlyError(e));
          rethrow;
        } catch (e) {
          snack(friendlyError(e));
          rethrow;
        }
      },
      onGoogle: () async {
        try {
          await ref.read(authRepositoryProvider).signInWithGoogle();
          afterAnimation(onSignedIn);
        } on ActionCancelled {
          rethrow;
        } catch (e) {
          snack(friendlyError(e));
          rethrow;
        }
      },
    );
  }
}
