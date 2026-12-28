import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/friendly_error.dart';
import '../data/providers.dart';
import '../motion/motion.dart';
import '../theme/runit_tokens.dart';
import '../widgets/bouncy_icon_button.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/otp_input.dart';
import '../widgets/runit_button.dart';
import '../widgets/runit_switcher.dart';
import '../widgets/runit_text_field.dart';
import 'auth_screen.dart' show AuthValidationFailed;
import 'verify_email_screen.dart' show ResendCodeButton;

/// Forgot password, in two steps without leaving the app:
/// 1. enter email → we send a 6-digit code;
/// 2. enter the code + a new password → signed in.
class PasswordResetScreen extends ConsumerStatefulWidget {
  const PasswordResetScreen({
    super.key,
    required this.onDone,
    required this.onBack,
    this.initialEmail,
  });

  /// Called once the new password is saved (the user is signed in by then).
  final VoidCallback onDone;
  final VoidCallback onBack;
  final String? initialEmail;

  @override
  ConsumerState<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends ConsumerState<PasswordResetScreen> {
  final _emailForm = GlobalKey<FormState>();
  final _passwordForm = GlobalKey<FormState>();
  final _otp = GlobalKey<OtpInputState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  bool _codeSent = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendCode() async {
    FocusScope.of(context).unfocus();
    if (!(_emailForm.currentState?.validate() ?? false)) throw const AuthValidationFailed();
    try {
      await ref.read(authRepositoryProvider).sendPasswordResetCode(_email.text.trim());
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (mounted) setState(() => _codeSent = true);
  }

  Future<void> _resend() async {
    try {
      await ref.read(authRepositoryProvider).sendPasswordResetCode(_email.text.trim());
      _snack('New code sent to ${_email.text.trim()}');
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final code = _otp.currentState?.code ?? '';
    final passwordOk = _passwordForm.currentState?.validate() ?? false;
    if (code.length < 6) _otp.currentState?.reject();
    if (code.length < 6 || !passwordOk) throw const AuthValidationFailed();

    try {
      await ref.read(authRepositoryProvider).resetPassword(
            email: _email.text.trim(),
            code: code,
            newPassword: _password.text,
          );
    } catch (e) {
      if (friendlyError(e).contains('code')) _otp.currentState?.reject();
      _snack(friendlyError(e));
      rethrow;
    }
    _otp.currentState?.accept();
    HapticFeedback.mediumImpact().ignore();
    Future<void>.delayed(const Duration(milliseconds: 1050), () {
      if (mounted) widget.onDone();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, Space.xxl),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: BouncyIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                background: scheme.surfaceContainerHigh,
                onPressed: _codeSent ? () => setState(() => _codeSent = false) : widget.onBack,
              ),
            ),
            const SizedBox(height: Space.xl),
            RunitSwitcher(
              stateKey: _codeSent,
              child: _codeSent ? _codeStep(context) : _emailStep(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emailStep(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Form(
      key: _emailForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeSlideIn(child: Text('Reset your\npassword', style: text.displaySmall)),
          const SizedBox(height: Space.sm),
          FadeSlideIn(
            delay: MotionTokens.stagger,
            child: Text(
              'Enter your account email and we’ll send you a 6-digit code.',
              style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: Space.xl),
          FadeSlideIn(
            delay: MotionTokens.stagger * 2,
            child: RunitTextField(
              controller: _email,
              label: 'Email',
              icon: Icons.alternate_email_rounded,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.done,
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)
                  ? null
                  : 'Enter the email you signed up with',
            ),
          ),
          const SizedBox(height: Space.xl),
          FadeSlideIn(
            delay: MotionTokens.stagger * 3,
            child: RunitButton(label: 'Send code', onPressed: _sendCode),
          ),
        ],
      ),
    );
  }

  Widget _codeStep(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Form(
      key: _passwordForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeSlideIn(child: Text('Enter the\ncode', style: text.displaySmall)),
          const SizedBox(height: Space.sm),
          FadeSlideIn(
            delay: MotionTokens.stagger,
            child: Text(
              'We sent it to ${_email.text.trim()}. Then choose a new password.',
              style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: Space.xl),
          FadeSlideIn(
            delay: MotionTokens.stagger * 2,
            child: OtpInput(key: _otp, onCompleted: (_) => FocusScope.of(context).nextFocus()),
          ),
          const SizedBox(height: Space.lg),
          FadeSlideIn(
            delay: MotionTokens.stagger * 3,
            child: RunitTextField(
              controller: _password,
              label: 'New password',
              icon: Icons.lock_reset_rounded,
              obscure: true,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.done,
              validator: (v) => v.length < 8 ? 'Use at least 8 characters' : null,
            ),
          ),
          const SizedBox(height: Space.xl),
          FadeSlideIn(
            delay: MotionTokens.stagger * 4,
            child: RunitButton(label: 'Save new password', onPressed: _save),
          ),
          const SizedBox(height: Space.md),
          ResendCodeButton(onResend: _resend),
        ],
      ),
    );
  }
}
