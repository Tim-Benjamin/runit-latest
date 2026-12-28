import 'dart:async';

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
import 'auth_screen.dart' show AuthValidationFailed;

/// "Enter the 6-digit code we emailed you." Used after sign-up when
/// "Confirm email" is on, and when an unconfirmed account tries to sign in.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({
    super.key,
    required this.email,
    required this.onVerified,
    required this.onBack,
  });

  final String email;
  final VoidCallback onVerified;
  final VoidCallback onBack;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  final _otp = GlobalKey<OtpInputState>();
  bool _busy = false;

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _verify(String code) async {
    if (_busy) throw const ActionCancelled(); // already verifying this code
    if (code.length < 6) {
      _otp.currentState?.reject();
      throw const AuthValidationFailed();
    }
    _busy = true;
    try {
      await ref.read(authRepositoryProvider).verifySignUpCode(email: widget.email, code: code);
      _otp.currentState?.accept();
      HapticFeedback.mediumImpact().ignore();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) widget.onVerified();
    } catch (e) {
      _otp.currentState?.reject();
      _snack(friendlyError(e));
      rethrow;
    } finally {
      _busy = false;
    }
  }

  Future<void> _resend() async {
    try {
      await ref.read(authRepositoryProvider).resendSignUpCode(widget.email);
      _snack('New code sent to ${widget.email}');
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    const step = MotionTokens.stagger;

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
                onPressed: widget.onBack,
              ),
            ),
            const SizedBox(height: Space.xl),
            FadeSlideIn(child: Text('Check your\nemail', style: text.displaySmall)),
            const SizedBox(height: Space.sm),
            FadeSlideIn(
              delay: step,
              child: Text.rich(
                TextSpan(
                  text: 'Enter the 6-digit code we sent to ',
                  children: [
                    TextSpan(
                      text: widget.email,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: Space.xl),
            FadeSlideIn(
              delay: step * 2,
              child: OtpInput(
                key: _otp,
                onCompleted: (code) => unawaited(_verify(code).then((_) {}, onError: (_) {})),
              ),
            ),
            const SizedBox(height: Space.xl),
            FadeSlideIn(
              delay: step * 3,
              child: RunitButton(
                label: 'Verify',
                onPressed: () => _verify(_otp.currentState?.code ?? ''),
              ),
            ),
            const SizedBox(height: Space.md),
            ResendCodeButton(onResend: _resend),
          ],
        ),
      ),
    );
  }
}

/// "Resend code" with a cooldown so people don't hit the email rate limit.
class ResendCodeButton extends StatefulWidget {
  const ResendCodeButton({super.key, required this.onResend, this.cooldown = 45});

  final Future<void> Function() onResend;
  final int cooldown;

  @override
  State<ResendCodeButton> createState() => _ResendCodeButtonState();
}

class _ResendCodeButtonState extends State<ResendCodeButton> {
  Timer? _timer;
  late int _left = widget.cooldown;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _timer?.cancel();
    setState(() => _left = widget.cooldown);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _left--);
      if (_left <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _left > 0;
    return RunitButton(
      label: waiting ? 'Resend code in ${_left}s' : 'Resend code',
      variant: RunitButtonVariant.ghost,
      burst: false,
      onPressed: waiting
          ? null
          : () async {
              await widget.onResend();
              if (mounted) _start();
            },
    );
  }
}
