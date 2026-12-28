import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the MoMo payment sheet. Resolves true when a payment went through.
Future<bool> showPayCommission(BuildContext context) async {
  final paid = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const PayCommissionSheet(),
  );
  return paid ?? false;
}

/// What I owe RunIt, how close I am to the limit, and a Pay button.
class WalletCard extends ConsumerWidget {
  const WalletCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final wallet = ref.watch(myWalletProvider).value;
    final duration = Motion.of(context).essential(const Duration(milliseconds: 800));
    if (wallet == null) return const SizedBox(height: 120);

    final locked = wallet.locked;
    final accent = locked ? RunitColors.coral : (wallet.used > 0.7 ? RunitColors.amber : RunitColors.mint);

    return AnimatedContainer(
      duration: Motion.of(context).essential(MotionTokens.standard),
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        borderRadius: Corners.card,
        border: Border.all(color: accent.withValues(alpha: 0.55), width: locked ? 2 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(locked ? Icons.lock_rounded : Icons.account_balance_wallet_outlined, color: accent),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(locked ? 'Go online is locked' : 'Commission owed',
                    style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(end: wallet.owed),
                duration: duration,
                curve: MotionTokens.emphasizedCurve,
                builder: (context, v, _) => Text(ghs(v),
                    style: text.titleLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          ClipRRect(
            borderRadius: Corners.pill,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: wallet.used.clamp(0.0, 1.0)),
              duration: duration,
              curve: MotionTokens.emphasizedCurve,
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 8,
                color: accent,
                backgroundColor: scheme.surfaceContainerHigh,
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          Text(
            locked
                ? 'You’re over the ${ghs(wallet.limit)} limit. Pay with MoMo to take orders again.'
                : 'Limit ${ghs(wallet.limit)}. Above it, Go online locks until you pay.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (wallet.canPay) ...[
            const SizedBox(height: Space.md),
            RunitButton(
              label: 'Pay ${ghs(wallet.owed)} with MoMo',
              height: 50,
              icon: const Icon(Icons.phone_android_rounded),
              burst: false,
              onPressed: () async {
                await showPayCommission(context);
              },
            ),
          ],
        ],
      ),
    );
  }
}

enum _Stage { amount, opening, waiting, done, failed }

class PayCommissionSheet extends ConsumerStatefulWidget {
  const PayCommissionSheet({super.key});

  @override
  ConsumerState<PayCommissionSheet> createState() => _PayCommissionSheetState();
}

class _PayCommissionSheetState extends ConsumerState<PayCommissionSheet> with WidgetsBindingObserver {
  final _amount = TextEditingController();
  _Stage _stage = _Stage.amount;
  String? _error;
  PaymentCheckout? _checkout;
  StreamSubscription<CommissionPayment?>? _watch;
  Timer? _poll;
  int _polls = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final owed = ref.read(myWalletProvider).value?.owed ?? 0;
    _amount.text = owed.toStringAsFixed(2);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _watch?.cancel();
    _poll?.cancel();
    _amount.dispose();
    super.dispose();
  }

  /// Back from the checkout page: ask Paystack straight away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _stage == _Stage.waiting) _verify();
  }

  Future<void> _start() async {
    final owed = ref.read(myWalletProvider).value?.owed ?? 0;
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    if (amount < 1 || amount > owed + 0.001) {
      setState(() => _error = 'Enter between GH₵1.00 and ${ghs(owed)}');
      throw const AuthValidationFailed();
    }
    setState(() {
      _error = null;
      _stage = _Stage.opening;
    });
    try {
      final checkout = await ref.read(walletRepositoryProvider).startPayment(amount: amount);
      _checkout = checkout;
      _watch?.cancel().ignore();
      _poll?.cancel();
      _polls = 0;
      _watch = ref.read(walletRepositoryProvider).watchPayment(checkout.reference).listen(_onPayment);
      _poll = Timer.periodic(const Duration(seconds: 6), (_) {
        if (++_polls > 40) {
          _poll?.cancel();
          return;
        }
        _verify();
      });
      if (!mounted) return;
      setState(() => _stage = _Stage.waiting);
      await launchUrl(checkout.url, mode: LaunchMode.inAppWebView);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = friendlyError(e);
      });
      rethrow;
    }
  }

  Future<void> _verify() async {
    final ref0 = _checkout?.reference;
    if (ref0 == null || _stage != _Stage.waiting) return;
    try {
      final status = await ref.read(walletRepositoryProvider).verify(ref0);
      _apply(status);
    } catch (_) {
      // The webhook or the next poll will get it.
    }
  }

  /// "I've paid": check now, and say so if Paystack hasn't confirmed it yet.
  Future<void> _checkNow() async {
    await _verify();
    if (!mounted || _stage != _Stage.waiting) return;
    setState(() => _error = 'Not confirmed yet. Approve the MoMo prompt, then wait a moment.');
    throw const ActionCancelled(); // No success tick on the button.
  }

  void _onPayment(CommissionPayment? p) {
    if (p != null) _apply(p.status);
  }

  void _apply(PaymentStatus status) {
    if (!mounted || _stage != _Stage.waiting) return;
    if (status == PaymentStatus.success) {
      _poll?.cancel();
      closeInAppWebView().ignore();
      HapticFeedback.heavyImpact();
      setState(() => _stage = _Stage.done);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final size = MediaQuery.sizeOf(context);
        ParticleBurst.show(context, Offset(size.width / 2, size.height - 260), count: 36, power: 1.4);
      });
      Future<void>.delayed(const Duration(milliseconds: 1800), () {
        if (mounted) Navigator.of(context).pop(true);
      });
    } else if (status == PaymentStatus.failed || status == PaymentStatus.abandoned) {
      _poll?.cancel();
      closeInAppWebView().ignore();
      setState(() {
        _stage = _Stage.failed;
        _error = 'The payment didn’t go through. If money left your MoMo, wait for your balance to update before trying again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final wallet = ref.watch(myWalletProvider).value;
    final owed = wallet?.owed ?? 0;
    final motion = Motion.of(context);

    final Widget body = switch (_stage) {
      _Stage.amount || _Stage.opening || _Stage.failed => Column(
        key: const ValueKey('amount'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Pay commission', style: text.headlineSmall),
          const SizedBox(height: Space.xs),
          Text('You owe ${ghs(owed)}. Pay all of it, or part.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: Space.lg),
          Wrap(
            spacing: Space.sm,
            children: [
              for (final (label, value) in [
                ('All', owed),
                if (owed >= 4) ('Half', (owed / 2 * 100).roundToDouble() / 100),
                if (wallet != null && wallet.locked && owed >= 1) ('Just unlock', (owed - wallet.limit).clamp(1.0, owed)),
              ])
                ActionChip(
                  label: Text('$label · ${ghs(value)}'),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _amount.text = value.toStringAsFixed(2));
                  },
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          RunitTextField(
            controller: _amount,
            label: 'Amount',
            icon: Icons.payments_outlined,
            prefixText: 'GH₵ ',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,4}(\.\d{0,2})?'))],
          ),
          if (_error != null) ...[
            const SizedBox(height: Space.sm),
            Text(_error!, style: text.bodySmall?.copyWith(color: RunitColors.coral)),
          ],
          const SizedBox(height: Space.lg),
          RunitButton(
            label: _stage == _Stage.failed ? 'Try again' : 'Continue to MoMo',
            icon: const Icon(Icons.lock_outline_rounded),
            onPressed: _start,
          ),
          const SizedBox(height: Space.sm),
          Center(
            child: Text('Secured by Paystack · MTN, Telecel, AirtelTigo',
                style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        ],
      ),
      _Stage.waiting => Column(
        key: const ValueKey('waiting'),
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: Space.lg),
          const DispatchRadar(size: 150),
          const SizedBox(height: Space.lg),
          Text('Approve on your phone', style: text.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: Space.xs),
          Text(
            'Enter your MoMo PIN when the prompt pops up. This updates by itself once it goes through.',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          if (_error != null) ...[
            const SizedBox(height: Space.sm),
            Text(_error!, style: text.bodySmall?.copyWith(color: RunitColors.coral), textAlign: TextAlign.center),
          ],
          const SizedBox(height: Space.lg),
          Row(
            children: [
              Expanded(
                child: RunitButton(
                  label: 'Reopen checkout',
                  variant: RunitButtonVariant.secondary,
                  burst: false,
                  height: 48,
                  onPressed: () async {
                    final url = _checkout?.url;
                    if (url != null) await launchUrl(url, mode: LaunchMode.inAppWebView);
                  },
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: RunitButton(label: 'I’ve paid', height: 48, burst: false, onPressed: _checkNow),
              ),
            ],
          ),
        ],
      ),
      _Stage.done => Column(
        key: const ValueKey('done'),
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: Space.xl),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: motion.essential(const Duration(milliseconds: 700)),
            curve: Curves.elasticOut,
            builder: (context, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              width: 96,
              height: 96,
              decoration: const BoxDecoration(color: RunitColors.mint, shape: BoxShape.circle),
              child: const Icon(Icons.check_rounded, size: 56, color: RunitColors.cyprusInk),
            ),
          ),
          const SizedBox(height: Space.lg),
          Text('Paid ${ghs(_checkout?.amount)}', style: text.headlineSmall),
          const SizedBox(height: Space.xs),
          Text('Thanks! You’re clear to go online.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: Space.xl),
        ],
      ),
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: AnimatedSize(
        duration: motion.essential(MotionTokens.standard),
        curve: MotionTokens.emphasizedCurve,
        child: RunitSwitcher(stateKey: _stage == _Stage.opening ? _Stage.amount : _stage, child: body),
      ),
    );
  }
}

/// Commission added by deliveries and taken off by payments.
class LedgerList extends ConsumerWidget {
  const LedgerList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final rows = ref.watch(myLedgerProvider).value ?? const <LedgerEntry>[];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final e in rows.take(12))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(
                  switch (e.kind) {
                    LedgerKind.commission => Icons.receipt_outlined,
                    LedgerKind.payment => Icons.check_circle_outline_rounded,
                    LedgerKind.adjustment => Icons.tune_rounded,
                  },
                  size: 20,
                  color: e.amount < 0 ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        switch (e.kind) {
                          LedgerKind.commission => 'Commission',
                          LedgerKind.payment => 'MoMo payment',
                          LedgerKind.adjustment => 'Adjustment',
                        },
                        style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        [
                          ?e.note,
                          '${MaterialLocalizations.of(context).formatShortMonthDay(e.createdAt)} '
                              '${TimeOfDay.fromDateTime(e.createdAt).format(context)}',
                        ].join(' · '),
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${e.amount < 0 ? '−' : '+'}${ghs(e.amount.abs())}',
                  style: text.titleSmall?.copyWith(
                    color: e.amount < 0 ? scheme.primary : scheme.onSurface,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
