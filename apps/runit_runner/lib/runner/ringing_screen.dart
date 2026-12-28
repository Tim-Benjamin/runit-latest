import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

/// Full-screen incoming order, like an incoming call: ringtone, vibration,
/// pulsing rings and a countdown. Accept, counter-offer or decline.
class RingingScreen extends ConsumerStatefulWidget {
  const RingingScreen({
    super.key,
    required this.orderId,
    required this.onAccepted,
    required this.onClose,
  });

  final String orderId;
  final ValueChanged<String> onAccepted;
  final VoidCallback onClose;

  @override
  ConsumerState<RingingScreen> createState() => _RingingScreenState();
}

class _RingingScreenState extends ConsumerState<RingingScreen> with TickerProviderStateMixin {
  final _player = AudioPlayer();
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  Timer? _buzz;
  Timer? _tick;
  RunitOrder? _order;
  bool _closing = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // This screen rings now; silence the lock-screen notification for it.
    RunitPush.ringingOrderId = widget.orderId;
    unawaited(RunitPush.cancelRing(widget.orderId));
    unawaited(_load());
    unawaited(_ring());
    _buzz = Timer.periodic(const Duration(milliseconds: 1100), (_) => HapticFeedback.heavyImpact());
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Motion.of(context).isOff && !_pulse.isAnimating) _pulse.repeat();
  }

  Future<void> _ring() async {
    try {
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.play(AssetSource('sounds/ring.wav'), volume: 1);
    } catch (_) {}
  }

  Future<void> _load() async {
    try {
      final order = await ref.read(ordersRepositoryProvider).order(widget.orderId);
      if (mounted) setState(() => _order = order);
    } catch (_) {}
  }

  void _silence() {
    _buzz?.cancel();
    _player.stop().ignore();
  }

  void _close([String? message]) {
    if (_closing) return;
    _closing = true;
    _silence();
    if (message != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
    widget.onClose();
  }

  @override
  void dispose() {
    if (RunitPush.ringingOrderId == widget.orderId) RunitPush.ringingOrderId = null;
    _silence();
    _tick?.cancel();
    _pulse.dispose();
    _player.dispose().ignore();
    super.dispose();
  }

  OrderOffer? _myOffer(List<OrderOffer>? offers) =>
      offers?.where((o) => o.orderId == widget.orderId).firstOrNull;

  Future<void> _accept() async {
    _busy = true;
    _silence();
    try {
      await ref.read(ordersRepositoryProvider).accept(widget.orderId);
    } catch (e) {
      _busy = false;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      rethrow;
    }
    _closing = true;
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) widget.onAccepted(widget.orderId);
    });
  }

  Future<void> _counter(double fee) async {
    _busy = true;
    try {
      await ref.read(ordersRepositoryProvider).counter(widget.orderId, fee);
    } catch (e) {
      _busy = false;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      rethrow;
    }
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      _close('Counter-offer of ${ghs(fee)} sent. You’ll be assigned if the customer accepts.');
    });
  }

  Future<void> _decline() async {
    _silence();
    try {
      await ref.read(ordersRepositoryProvider).decline(widget.orderId);
    } catch (_) {}
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final offer = _myOffer(ref.watch(myOffersProvider).value);

    // Stop ringing when the offer ends: taken by someone else, missed, cancelled.
    if (!_busy && !_closing && offer != null && offer.status != OfferStatus.ringing) {
      final message = switch (offer.status) {
        OfferStatus.superseded => 'Another runner took that order.',
        OfferStatus.missed => 'Missed. We’ll ring you for the next one.',
        _ => null,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) => _close(message));
    }

    final expires = offer?.expiresAt;
    const total = 20.0;
    final left = expires == null
        ? total
        : (expires.difference(DateTime.now()).inMilliseconds / 1000).clamp(0.0, total);
    if (expires != null && left <= 0 && !_busy && !_closing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close('Missed. We’ll ring you for the next one.'));
    }

    final order = _order;
    final suggested = order?.suggestedFee ?? 0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: RunitColors.cyprusInk,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              children: [
                Row(
                  children: [
                    const LiveDot(size: 8),
                    Text('New order',
                        style: text.titleMedium?.copyWith(color: RunitColors.sand)),
                    const Spacer(),
                    Text('${left.ceil()}s',
                        style: text.titleMedium?.copyWith(
                          color: left < 6 ? RunitColors.coral : RunitColors.sand,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        )),
                  ],
                ),
                const Spacer(),
                // Pulsing rings + countdown arc around the category icon.
                SizedBox.square(
                  dimension: 230,
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, child) => CustomPaint(
                      painter: _RingPainter(_pulse.value, left / total),
                      child: child,
                    ),
                    child: Center(
                      child: Container(
                        width: 110,
                        height: 110,
                        decoration: const BoxDecoration(color: RunitColors.mint, shape: BoxShape.circle),
                        child: Icon(order?.category.icon ?? Icons.delivery_dining_rounded,
                            size: 52, color: RunitColors.cyprusInk),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Space.xl),
                Text(
                  order == null ? '…' : ghs(order.suggestedFee),
                  style: text.displayMedium?.copyWith(color: RunitColors.mint),
                ),
                Text('delivery fee', style: text.bodyMedium?.copyWith(color: RunitColors.mutedOnDark)),
                const SizedBox(height: Space.lg),
                if (order != null) _Details(order: order, offer: offer),
                const Spacer(),
                if (order != null) ...[
                  Row(
                    children: [
                      for (final add in [1.0, 2.0, 5.0]) ...[
                        Expanded(
                          child: RunitButton(
                            label: '+${add.toStringAsFixed(0)}',
                            height: 46,
                            variant: RunitButtonVariant.secondary,
                            burst: false,
                            onPressed: () => _counter(suggested + add),
                          ),
                        ),
                        if (add != 5.0) const SizedBox(width: Space.sm),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('Counter-offer a higher fee',
                      style: text.bodySmall?.copyWith(color: RunitColors.mutedOnDark)),
                  const SizedBox(height: Space.lg),
                ],
                Row(
                  children: [
                    BouncyIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Decline',
                      size: 64,
                      color: Colors.white,
                      background: RunitColors.coral,
                      onPressed: _decline,
                    ),
                    const SizedBox(width: Space.lg),
                    Expanded(
                      child: Theme(
                        data: Theme.of(context).copyWith(
                          colorScheme: Theme.of(context).colorScheme.copyWith(
                                primary: RunitColors.mint,
                                onPrimary: RunitColors.cyprusInk,
                              ),
                        ),
                        child: RunitButton(
                          label: 'Accept',
                          icon: const Icon(Icons.check_rounded),
                          height: 64,
                          onPressed: order == null ? null : _accept,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.order, required this.offer});

  final RunitOrder order;
  final OrderOffer? offer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget row(IconData icon, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(icon, size: 18, color: RunitColors.mint),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(value,
                    style: text.bodyMedium?.copyWith(color: RunitColors.sand),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: RunitColors.sand.withValues(alpha: 0.06),
        borderRadius: Corners.card,
      ),
      child: Column(
        children: [
          row(order.category.icon, order.description),
          row(Icons.storefront_outlined, order.pickupName ?? 'Runner’s choice of shop'),
          row(Icons.flag_outlined, order.dropoffLabel),
          row(Icons.route_outlined, [
            if (offer?.distanceM != null) '${distanceLabel(offer!.distanceM)} from you',
            if (order.distanceM > 0) '${distanceLabel(order.distanceM)} trip',
          ].join(' · ').ifEmpty('Near you')),
          if (order.itemBudget > 0)
            row(Icons.payments_outlined, 'You front up to ${ghs(order.itemBudget)} for items'),
        ],
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.pulse, this.remaining);

  final double pulse;
  final double remaining; // 1 → 0

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    for (final lag in [0.0, 0.33, 0.66]) {
      final p = (pulse + lag) % 1.0;
      canvas.drawCircle(
        c,
        58 + (r - 58) * Curves.easeOut.transform(p),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = RunitColors.mint.withValues(alpha: 0.45 * (1 - p)),
      );
    }
    // Countdown arc.
    final rect = Rect.fromCircle(center: c, radius: 70);
    canvas.drawArc(rect, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = RunitColors.sand.withValues(alpha: 0.12));
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * remaining, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = remaining < 0.3 ? RunitColors.coral : RunitColors.mint);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.pulse != pulse || old.remaining != remaining;
}
