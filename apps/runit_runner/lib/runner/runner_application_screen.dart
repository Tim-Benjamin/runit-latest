import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

/// Runner application: campus, delivery method and MoMo details.
class RunnerApplicationScreen extends ConsumerStatefulWidget {
  const RunnerApplicationScreen({
    super.key,
    required this.onSubmitted,
    required this.onSignOut,
    this.existing,
  });

  final VoidCallback onSubmitted;
  final Future<void> Function() onSignOut;

  /// Previous (rejected) application, used to pre-fill the form.
  final RunnerProfile? existing;

  @override
  ConsumerState<RunnerApplicationScreen> createState() => _RunnerApplicationScreenState();
}

class _RunnerApplicationScreenState extends ConsumerState<RunnerApplicationScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _phone = TextEditingController();
  late final _momo = TextEditingController(text: widget.existing?.momoNumber);
  late final _momoName = TextEditingController(text: widget.existing?.momoName);
  late final _studentId = TextEditingController(text: widget.existing?.studentId);
  late DeliveryMethod _method = widget.existing?.deliveryMethod ?? DeliveryMethod.walking;
  String? _campusId;

  static final _phonePattern = RegExp(r'^\+?[0-9]{9,15}$');

  static String _clean(String v) => v.replaceAll(RegExp(r'[\s-]'), '');

  @override
  void initState() {
    super.initState();
    _campusId = widget.existing?.campusId;
    final phone = ref.read(myProfileProvider).value?.phone;
    if (phone != null) _phone.text = phone;
  }

  @override
  void dispose() {
    _phone.dispose();
    _momo.dispose();
    _momoName.dispose();
    _studentId.dispose();
    super.dispose();
  }

  String? _validatePhone(String v) {
    if (v.isEmpty) return 'Enter a phone number';
    return _phonePattern.hasMatch(_clean(v)) ? null : 'Use digits only, e.g. 0241234567';
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit(List<Campus> campuses) async {
    FocusScope.of(context).unfocus();
    final formOk = _formKey.currentState?.validate() ?? false;
    final campusId = _campusId ?? (campuses.isNotEmpty ? campuses.first.id : null);
    if (campusId == null) {
      _snack('Pick your campus');
      throw const AuthValidationFailed();
    }
    if (!formOk) throw const AuthValidationFailed();

    try {
      await ref.read(runitRepositoryProvider).submitRunnerApplication(
            campusId: campusId,
            method: _method,
            momoNumber: _clean(_momo.text),
            momoName: _momoName.text.trim(),
            studentId: _studentId.text.trim(),
            phone: _clean(_phone.text),
          );
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
    Future<void>.delayed(const Duration(milliseconds: 1000), widget.onSubmitted);
  }

  @override
  Widget build(BuildContext context) {
    final campuses = ref.watch(campusesProvider);
    return campuses.when(
      loading: () => const RunitLoadingView(message: 'Loading campuses…'),
      error: (e, _) =>
          RunitErrorView(error: e, onRetry: () => ref.invalidate(campusesProvider)),
      data: _form,
    );
  }

  Widget _form(List<Campus> campuses) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final selected = _campusId ?? (campuses.isNotEmpty ? campuses.first.id : null);
    final selectedCampus = campuses.where((c) => c.id == selected).firstOrNull;
    final commission = ((selectedCampus?.commissionRate ?? 0.2) * 100).round();
    const step = MotionTokens.stagger;

    Widget section(String title, int i, Widget child) => FadeSlideIn(
          delay: step * i,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: text.titleMedium),
              const SizedBox(height: Space.md),
              child,
            ],
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xl, Space.gutter, Space.xxl),
            children: [
              FadeSlideIn(
                child: Text(
                  widget.existing == null ? 'Become a\nrunner' : 'Update your\napplication',
                  style: text.displaySmall,
                ),
              ),
              const SizedBox(height: Space.sm),
              FadeSlideIn(
                delay: step,
                child: Text(
                  'A campus admin reviews every runner. This usually takes less than a day.',
                  style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: Space.xl),

              section(
                'Your campus',
                2,
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final c in campuses)
                      _ChoiceTile(
                        selected: c.id == selected,
                        onTap: () => setState(() => _campusId = c.id),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(c.code, style: text.titleMedium),
                            Text(
                              c.isLive ? c.city : 'Coming soon',
                              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Space.xl),

              section(
                'How will you deliver?',
                3,
                GridView.count(
                  crossAxisCount: 4,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: Space.sm,
                  childAspectRatio: 0.82,
                  children: [
                    for (final m in DeliveryMethod.values)
                      _ChoiceTile(
                        padding: const EdgeInsets.all(Space.xs),
                        selected: m == _method,
                        onTap: () => setState(() => _method = m),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedScale(
                              scale: m == _method ? 1.2 : 1,
                              duration: Motion.of(context).essential(MotionTokens.standard),
                              curve: Curves.easeOutBack,
                              child: Icon(m.icon, size: 28),
                            ),
                            const SizedBox(height: Space.xs),
                            Text(
                              m.label,
                              style: text.labelSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Space.xl),

              section(
                'Contact & payment',
                4,
                Column(
                  children: [
                    RunitTextField(
                      controller: _phone,
                      label: 'Phone number',
                      icon: Icons.phone_rounded,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      validator: _validatePhone,
                    ),
                    const SizedBox(height: Space.md),
                    RunitTextField(
                      controller: _momo,
                      label: 'MoMo number',
                      icon: Icons.account_balance_wallet_outlined,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      validator: _validatePhone,
                    ),
                    const SizedBox(height: Space.md),
                    RunitTextField(
                      controller: _momoName,
                      label: 'Name on MoMo account',
                      icon: Icons.badge_outlined,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => v.length < 2 ? 'Enter the MoMo account name' : null,
                    ),
                    const SizedBox(height: Space.md),
                    RunitTextField(
                      controller: _studentId,
                      label: 'Student ID (optional)',
                      icon: Icons.school_outlined,
                      textInputAction: TextInputAction.done,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.lg),

              FadeSlideIn(
                delay: step * 5,
                child: Container(
                  padding: const EdgeInsets.all(Space.lg),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: Corners.card,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.payments_outlined, color: scheme.primary),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Text(
                          'Customers pay you in cash. RunIt’s $commission% commission is '
                          'settled by MoMo, and you go offline automatically if it '
                          'builds up past your campus limit.',
                          style: text.bodyMedium?.copyWith(height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.xl),

              FadeSlideIn(
                delay: step * 6,
                child: RunitButton(
                  label: widget.existing == null ? 'Submit application' : 'Re-submit',
                  onPressed: () => _submit(campuses),
                ),
              ),
              const SizedBox(height: Space.sm),
              RunitButton(
                label: 'Sign out',
                variant: RunitButtonVariant.ghost,
                onPressed: widget.onSignOut,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Selectable card with an animated border and a soft lift when chosen.
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.selected,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
  });

  final EdgeInsets padding;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = Motion.of(context).essential(MotionTokens.standard);
    return PressableScale(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: duration,
          curve: MotionTokens.standardCurve,
          padding: padding,
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
            borderRadius: const BorderRadius.all(Corners.md),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: selected ? 0.16 : 0),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: IconTheme(
            data: IconThemeData(color: selected ? scheme.primary : scheme.onSurfaceVariant),
            child: child,
          ),
        ),
      ),
    );
  }
}
