import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'live_tracking_map.dart';
import 'rate_runner_card.dart';

/// Live view of one order. Everything updates through Supabase Realtime:
/// searching (radar + counter-offers) → runner on the job (timeline, call)
/// → delivered (celebration + receipt) / cancelled / expired.
class OrderTrackingScreen extends ConsumerStatefulWidget {
  const OrderTrackingScreen({super.key, required this.orderId, required this.onClose});

  final String orderId;
  final VoidCallback onClose;

  @override
  ConsumerState<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends ConsumerState<OrderTrackingScreen> {
  Timer? _nudge;
  List<CounterOffer> _counters = const [];
  OrderStatus? _lastStatus;

  @override
  void initState() {
    super.initState();
    // While this order is on screen, its push banners stay quiet.
    RunitPush.visibleOrderId = widget.orderId;
    // Keep dispatch moving while we wait (backs up pg_cron).
    _nudge = Timer.periodic(const Duration(seconds: 8), (_) {
      final status = ref.read(orderProvider(widget.orderId)).value?.status;
      if (status == OrderStatus.pending) {
        ref.read(ordersRepositoryProvider).nudge(widget.orderId).ignore();
      }
    });
    unawaited(_loadCounters());
  }

  @override
  void dispose() {
    if (RunitPush.visibleOrderId == widget.orderId) RunitPush.visibleOrderId = null;
    _nudge?.cancel();
    super.dispose();
  }

  Future<void> _loadCounters() async {
    try {
      final list = await ref.read(ordersRepositoryProvider).counters(widget.orderId);
      if (mounted) setState(() => _counters = list);
    } catch (_) {}
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: const Text('Runners will stop being rung for it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel order')),
        ],
      ),
    );
    if (ok != true) throw const ActionCancelled();
    try {
      await ref.read(ordersRepositoryProvider).cancel(widget.orderId);
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Refresh counter-offers whenever the timeline gets a 'countered' event.
    ref.listen(orderEventsProvider(widget.orderId), (prev, next) {
      final before = prev?.value?.where((e) => e.kind == 'countered').length ?? 0;
      final after = next.value?.where((e) => e.kind == 'countered').length ?? 0;
      if (after > before) {
        HapticFeedback.mediumImpact();
        unawaited(_loadCounters());
      }
    });

    // Celebrate the moment it flips to delivered while we're watching.
    ref.listen(orderProvider(widget.orderId), (prev, next) {
      final status = next.value?.status;
      if (_lastStatus != null && status != _lastStatus) {
        HapticFeedback.mediumImpact();
        if (status == OrderStatus.delivered) {
          final size = MediaQuery.sizeOf(context);
          ParticleBurst.show(context, Offset(size.width / 2, size.height * 0.3), count: 40, power: 1.6);
        }
      }
      _lastStatus = status ?? _lastStatus;
    });

    final orderAsync = ref.watch(orderProvider(widget.orderId));
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: orderAsync.when(
          loading: () => const Center(child: LiveDot(size: 14)),
          error: (e, _) => RunitErrorView(
            error: e,
            onRetry: () => ref.invalidate(orderProvider(widget.orderId)),
          ),
          data: (order) {
            if (order == null) {
              return Center(child: Text('Order not found', style: Theme.of(context).textTheme.titleMedium));
            }
            _lastStatus ??= order.status;
            final group = switch (order.status) {
              OrderStatus.pending => 'pending',
              OrderStatus.delivered => 'delivered',
              OrderStatus.cancelled || OrderStatus.expired => 'closed',
              _ => 'progress',
            };
            return ListView(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, Space.xxl),
              children: [
                Row(
                  children: [
                    BouncyIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      background: scheme.surfaceContainerHigh,
                      onPressed: widget.onClose,
                    ),
                    const Spacer(),
                    Text(order.title, style: Theme.of(context).textTheme.titleMedium),
                    const Spacer(),
                    const SizedBox(width: 46),
                  ],
                ),
                const SizedBox(height: Space.lg),
                RunitSwitcher(
                  stateKey: group,
                  child: switch (group) {
                    'pending' => _Searching(
                        order: order,
                        counters: _counters,
                        onAcceptCounter: (c) async {
                          try {
                            await ref.read(ordersRepositoryProvider).acceptCounter(order.id, c.runnerId);
                          } catch (e) {
                            _snack(friendlyError(e));
                            unawaited(_loadCounters());
                            rethrow;
                          }
                        },
                        onCancel: _cancel,
                      ),
                    'progress' => _InProgress(order: order, onCancel: _cancel),
                    'delivered' => _Delivered(order: order, onDone: widget.onClose),
                    _ => _Closed(order: order, onDone: widget.onClose),
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ── Searching ──────────────────────────────────────────────────────────────
class _Searching extends StatelessWidget {
  const _Searching({
    required this.order,
    required this.counters,
    required this.onAcceptCounter,
    required this.onCancel,
  });

  final RunitOrder order;
  final List<CounterOffer> counters;
  final Future<void> Function(CounterOffer) onAcceptCounter;
  final Future<void> Function() onCancel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: DispatchRadar()),
        const SizedBox(height: Space.lg),
        Text('Finding your runner', style: text.headlineMedium, textAlign: TextAlign.center),
        const SizedBox(height: Space.xs),
        Text(
          order.dispatchWave <= 1
              ? 'Ringing the runners closest to you…'
              : 'Ringing more runners nearby (round ${order.dispatchWave})…',
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.xl),
        if (counters.isNotEmpty) ...[
          Text('Counter-offers', style: text.titleMedium),
          const SizedBox(height: Space.sm),
          for (final (i, c) in counters.indexed)
            FadeSlideIn(
              key: ValueKey(c.runnerId),
              delay: MotionTokens.stagger * i,
              child: Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: _CounterCard(counter: c, onAccept: () => onAcceptCounter(c)),
              ),
            ),
          const SizedBox(height: Space.md),
        ],
        _OrderSummary(order: order),
        const SizedBox(height: Space.lg),
        RunitButton(
          label: 'Cancel order',
          variant: RunitButtonVariant.ghost,
          burst: false,
          onPressed: onCancel,
        ),
      ],
    );
  }
}

class _CounterCard extends StatelessWidget {
  const _CounterCard({required this.counter, required this.onAccept});

  final CounterOffer counter;
  final Future<void> Function() onAccept;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: Corners.card,
        border: Border.all(color: RunitColors.amber.withValues(alpha: 0.6), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: RunitColors.cyprus,
                child: Icon(counter.deliveryMethod.icon, color: RunitColors.sand, size: 20),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(counter.firstName, style: text.titleMedium),
                    Text(
                      '${ratingLabel(counter.rating, counter.ratingsCount)} · ${counter.deliveryMethod.label} · '
                      '${counter.deliveriesCount} deliveries',
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Text(ghs(counter.counterFee), style: text.titleLarge),
            ],
          ),
          const SizedBox(height: Space.md),
          RunitButton(label: 'Accept ${ghs(counter.counterFee)} fee', height: 48, onPressed: onAccept),
        ],
      ),
    );
  }
}

// ── In progress ────────────────────────────────────────────────────────────
class _InProgress extends ConsumerWidget {
  const _InProgress({required this.order, required this.onCancel});

  final RunitOrder order;
  final Future<void> Function() onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final contact = ref.watch(orderContactProvider(order.id)).value;
    final duration = Motion.of(context).essential(MotionTokens.emphasized);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSwitcher(
          duration: duration,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a),
              child: child,
            ),
          ),
          child: Text(
            switch (order.status) {
              OrderStatus.accepted when order.buyingAt != null =>
                '${contact?.firstName ?? 'Your runner'} is buying your items',
              OrderStatus.accepted => '${contact?.firstName ?? 'Your runner'} is on it',
              OrderStatus.onTheWay => 'Picked up, heading to you',
              OrderStatus.arrived => '${contact?.firstName ?? 'Your runner'} is outside',
              _ => order.status.label,
            },
            key: ValueKey((order.status, order.buyingAt != null)),
            style: text.headlineMedium,
          ),
        ),
        const SizedBox(height: Space.lg),
        FadeSlideIn(child: LiveTrackingMap(order: order, method: contact?.deliveryMethod)),
        const SizedBox(height: Space.md),
        if (contact != null) _RunnerCard(contact: contact),
        const SizedBox(height: Space.xl),
        OrderStatusTimeline(order: order),
        const SizedBox(height: Space.md),
        _OrderSummary(order: order),
        if (order.canCustomerCancel) ...[
          const SizedBox(height: Space.lg),
          RunitButton(
            label: 'Cancel order',
            variant: RunitButtonVariant.ghost,
            burst: false,
            onPressed: onCancel,
          ),
        ] else if (order.status == OrderStatus.accepted) ...[
          const SizedBox(height: Space.lg),
          Text(
            'Your runner is paying for your items, so this order can’t be cancelled now. '
            'Call them if something is wrong.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _RunnerCard extends StatelessWidget {
  const _RunnerCard({required this.contact});

  final OrderContact contact;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final phone = contact.phone;
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: const BoxDecoration(color: RunitColors.cyprus, borderRadius: Corners.card),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: RunitColors.mint,
            foregroundImage: contact.avatarUrl == null ? null : NetworkImage(contact.avatarUrl!),
            child: Text(
              contact.firstName.characters.first.toUpperCase(),
              style: text.titleLarge?.copyWith(color: RunitColors.cyprusInk),
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(contact.fullName, style: text.titleMedium?.copyWith(color: RunitColors.sand)),
                Text(
                  [
                    ratingLabel(contact.rating, contact.ratingsCount),
                    if (contact.deliveryMethod != null) contact.deliveryMethod!.label,
                    if (contact.deliveriesCount != null) '${contact.deliveriesCount} deliveries',
                  ].join(' · '),
                  style: text.bodySmall?.copyWith(color: RunitColors.sand.withValues(alpha: 0.7)),
                ),
              ],
            ),
          ),
          if (phone != null && phone.isNotEmpty) ...[
            BouncyIconButton(
              icon: Icons.chat_bubble_outline_rounded,
              tooltip: 'Text',
              color: RunitColors.sand,
              onPressed: () => Launch.sms(phone),
            ),
            BouncyIconButton(
              icon: Icons.call_rounded,
              tooltip: 'Call',
              color: RunitColors.cyprusInk,
              background: RunitColors.mint,
              onPressed: () => Launch.call(phone),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Delivered / closed ────────────────────────────────────────────────────
class _Delivered extends StatelessWidget {
  const _Delivered({required this.order, required this.onDone});

  final RunitOrder order;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.xl),
        Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Motion.of(context).essential(const Duration(milliseconds: 700)),
            curve: Curves.elasticOut,
            builder: (context, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              width: 110,
              height: 110,
              decoration: const BoxDecoration(color: RunitColors.mint, shape: BoxShape.circle),
              child: const Icon(Icons.check_rounded, size: 64, color: RunitColors.cyprusInk),
            ),
          ),
        ),
        const SizedBox(height: Space.xl),
        Text('Delivered!', style: text.displaySmall, textAlign: TextAlign.center),
        const SizedBox(height: Space.xs),
        Text('Enjoy. Thanks for using RunIt.', style: text.bodyLarge, textAlign: TextAlign.center),
        const SizedBox(height: Space.xl),
        RateRunnerCard(order: order),
        const SizedBox(height: Space.md),
        _OrderSummary(order: order),
        const SizedBox(height: Space.xl),
        RunitButton(label: 'Done', onPressed: onDone),
      ],
    );
  }
}

class _Closed extends StatelessWidget {
  const _Closed({required this.order, required this.onDone});

  final RunitOrder order;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final expired = order.status == OrderStatus.expired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.xl),
        Icon(expired ? Icons.timer_off_outlined : Icons.cancel_outlined, size: 72, color: scheme.onSurfaceVariant),
        const SizedBox(height: Space.lg),
        Text(
          expired ? 'No runner took it' : 'Order cancelled',
          style: text.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.xs),
        Text(
          expired
              ? 'All nearby runners were busy. Try again in a few minutes.'
              : (order.cancelReason ?? 'This order was cancelled.'),
          style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.xl),
        RunitButton(label: 'Back home', onPressed: onDone),
      ],
    );
  }
}

// ── Shared summary card ────────────────────────────────────────────────────
class _OrderSummary extends StatelessWidget {
  const _OrderSummary({required this.order});

  final RunitOrder order;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    Widget line(String label, String value, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Text(label, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
              ),
              const SizedBox(width: Space.md),
              Flexible(
                flex: 3,
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: (strong ? text.titleMedium : text.bodyMedium)?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CategoryBadge(category: order.category, size: 40),
                const SizedBox(width: Space.md),
                Expanded(child: Text(order.description, style: text.bodyMedium, maxLines: 3, overflow: TextOverflow.ellipsis)),
              ],
            ),
            if (order.detailRows.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              for (final (label, value) in order.detailRows) line(label, value),
            ],
            const SizedBox(height: Space.md),
            if (order.pickupName != null) line('From (A)', order.pickupName!),
            line('To (B)', order.dropoffLabel),
            const Divider(height: Space.xl),
            if (order.category.buysItems)
              line(order.itemCost != null ? 'Items' : 'Items (up to)', ghs(order.itemCost ?? order.itemBudget)),
            line('Delivery fee', ghs(order.agreedFee)),
            line('Pay in cash', ghs(order.amountDue), strong: true),
          ],
        ),
      ),
    );
  }
}
