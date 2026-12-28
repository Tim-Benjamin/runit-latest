import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/motion.dart';
import '../theme/runit_tokens.dart';
import '../widgets/bouncy_icon_button.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/google_mark.dart';
import '../widgets/runit_button.dart';
import '../widgets/runit_text_field.dart';

enum AuthMode { signIn, signUp }

@immutable
class AuthFormData {
  const AuthFormData({this.name, required this.email, required this.password});

  final String? name;
  final String email;
  final String password;
}

/// Thrown by the form when validation fails, so the submit button shakes.
class AuthValidationFailed implements Exception {
  const AuthValidationFailed();
}

/// Sign in / sign up, shared by both apps.
///
/// Callbacks return Futures: the submit and Google buttons show a spinner
/// while they run, a check mark when they finish, and a shake if they throw.
class RunitAuthScreen extends StatefulWidget {
  const RunitAuthScreen({
    super.key,
    required this.initialMode,
    required this.onSubmit,
    required this.onGoogle,
    required this.onBack,
    this.onApple,
    this.onForgotPassword,
    this.signUpTitle = 'Create your\naccount',
    this.signUpSubtitle = 'It takes less than a minute.',
    this.signInTitle = 'Welcome\nback',
    this.signInSubtitle = 'Sign in to pick up where you left off.',
  });

  final AuthMode initialMode;
  final Future<void> Function(AuthMode mode, AuthFormData data) onSubmit;
  final Future<void> Function() onGoogle;
  final Future<void> Function()? onApple;
  final VoidCallback? onForgotPassword;
  final VoidCallback onBack;
  final String signUpTitle;
  final String signUpSubtitle;
  final String signInTitle;
  final String signInSubtitle;

  @override
  State<RunitAuthScreen> createState() => _RunitAuthScreenState();
}

class _RunitAuthScreenState extends State<RunitAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late AuthMode _mode = widget.initialMode;

  bool get _signUp => _mode == AuthMode.signUp;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _setMode(AuthMode mode) {
    if (mode == _mode) return;
    HapticFeedback.selectionClick();
    _formKey.currentState?.reset();
    setState(() => _mode = mode);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      throw const AuthValidationFailed();
    }
    await widget.onSubmit(
      _mode,
      AuthFormData(
        name: _signUp ? _name.text.trim() : null,
        email: _email.text.trim(),
        password: _password.text,
      ),
    );
  }

  static String? _validateEmail(String v) {
    if (v.isEmpty) return 'Enter your email';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) {
      return "That email doesn't look right";
    }
    return null;
  }

  String? _validatePassword(String v) {
    if (v.isEmpty) return 'Enter your password';
    if (_signUp && v.length < 8) return 'Use at least 8 characters';
    return null;
  }

  static String? _validateName(String v) =>
      v.length < 2 ? 'Tell us your name' : null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final motion = Motion.of(context);
    final swap = motion.essential(MotionTokens.standard + const Duration(milliseconds: 80));
    final showApple =
        widget.onApple != null && defaultTargetPlatform == TargetPlatform.iOS;

    // Entrances start a little late so they play after the morph opens.
    Duration at(int i) =>
        const Duration(milliseconds: 260) + MotionTokens.stagger * i;

    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _formKey,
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

              // Title swaps with a vertical slide when the mode changes.
              FadeSlideIn(
                delay: at(0),
                child: AnimatedSwitcher(
                  duration: swap,
                  switchInCurve: MotionTokens.emphasizedCurve,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topLeft,
                    children: [...previous, if (current != null) current],
                  ),
                  transitionBuilder: (child, animation) {
                    final incoming = child.key == ValueKey(_mode);
                    final offset = Tween<Offset>(
                      begin: Offset(0, incoming ? 0.35 : -0.35),
                      end: Offset.zero,
                    ).animate(animation);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(position: offset, child: child),
                    );
                  },
                  child: Column(
                    key: ValueKey(_mode),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _signUp ? widget.signUpTitle : widget.signInTitle,
                        style: text.displaySmall,
                      ),
                      const SizedBox(height: Space.sm),
                      Text(
                        _signUp ? widget.signUpSubtitle : widget.signInSubtitle,
                        style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.xl),

              FadeSlideIn(
                delay: at(1),
                child: _ModeToggle(mode: _mode, onChanged: _setMode),
              ),
              const SizedBox(height: Space.xl),

              // Name field grows in and out with the mode.
              AnimatedSize(
                duration: swap,
                curve: MotionTokens.emphasizedCurve,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: swap,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
                      child: child,
                    ),
                  ),
                  child: _signUp
                      ? Padding(
                          key: const ValueKey('name'),
                          padding: const EdgeInsets.only(bottom: Space.md),
                          child: RunitTextField(
                            controller: _name,
                            label: 'Full name',
                            icon: Icons.person_outline_rounded,
                            validator: _validateName,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.words,
                            autofillHints: const [AutofillHints.name],
                          ),
                        )
                      : const SizedBox(key: ValueKey('no-name'), width: double.infinity),
                ),
              ),
              FadeSlideIn(
                delay: at(2),
                child: RunitTextField(
                  controller: _email,
                  label: 'Email',
                  icon: Icons.alternate_email_rounded,
                  validator: _validateEmail,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                ),
              ),
              const SizedBox(height: Space.md),
              FadeSlideIn(
                delay: at(3),
                child: RunitTextField(
                  controller: _password,
                  label: 'Password',
                  icon: Icons.lock_outline_rounded,
                  obscure: true,
                  validator: _validatePassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: [
                    _signUp ? AutofillHints.newPassword : AutofillHints.password,
                  ],
                ),
              ),

              AnimatedSize(
                duration: swap,
                curve: MotionTokens.emphasizedCurve,
                child: _signUp || widget.onForgotPassword == null
                    ? const SizedBox(height: Space.xl, width: double.infinity)
                    : Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: widget.onForgotPassword,
                          child: const Text('Forgot password?'),
                        ),
                      ),
              ),

              FadeSlideIn(
                delay: at(4),
                child: RunitButton(
                  label: _signUp ? 'Create account' : 'Sign in',
                  onPressed: _submit,
                ),
              ),
              const SizedBox(height: Space.xl),

              FadeSlideIn(
                delay: at(5),
                child: Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.md),
                      child: Text(
                        'or',
                        style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
              ),
              const SizedBox(height: Space.xl),

              FadeSlideIn(
                delay: at(6),
                child: RunitButton(
                  label: 'Continue with Google',
                  icon: const GoogleMark(),
                  variant: RunitButtonVariant.secondary,
                  onPressed: widget.onGoogle,
                ),
              ),
              if (showApple) ...[
                const SizedBox(height: Space.md),
                FadeSlideIn(
                  delay: at(7),
                  child: RunitButton(
                    label: 'Continue with Apple',
                    icon: const Icon(Icons.apple),
                    variant: RunitButtonVariant.secondary,
                    onPressed: widget.onApple,
                  ),
                ),
              ],

              const SizedBox(height: Space.xl),
              AnimatedOpacity(
                opacity: _signUp ? 1 : 0,
                duration: swap,
                child: Text(
                  'By creating an account you agree to the RunIt Terms and Privacy Policy.',
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Sign in | Sign up" switch with a pill that springs between the halves.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.mode, required this.onChanged});

  final AuthMode mode;
  final ValueChanged<AuthMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.labelLarge;
    final motion = Motion.of(context);
    final duration = motion.essential(const Duration(milliseconds: 460));
    final signUp = mode == AuthMode.signUp;

    Widget half(AuthMode m, String label) {
      final selected = m == mode;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(m),
            child: Center(
              child: AnimatedDefaultTextStyle(
                duration: duration,
                style: (text ?? const TextStyle()).copyWith(
                  fontSize: 15,
                  color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                ),
                child: Text(label),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 54,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: Corners.pill,
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: duration,
            curve: motion.isFull ? Curves.easeOutBack : MotionTokens.standardCurve,
            alignment: signUp ? Alignment.centerRight : Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: Corners.pill,
                  boxShadow: [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.25),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              half(AuthMode.signIn, 'Sign in'),
              half(AuthMode.signUp, 'Sign up'),
            ],
          ),
        ],
      ),
    );
  }
}
