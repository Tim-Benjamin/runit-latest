import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:runit_core/runit_core.dart';

/// The runner's job screen: what to get, where, who, and one big swipe for
/// each step: picked up → arrived → delivered.
class ActiveDeliveryScreen extends ConsumerStatefulWidget {
  const ActiveDeliveryScreen({super.key, required this.orderId, required this.onDone});

  final String orderId;
  final VoidCallback onDone;

  @override
  ConsumerState<ActiveDeliveryScreen> createState() => _ActiveDeliveryScreenState();
}

class _ActiveDeliveryScreenState extends ConsumerState<ActiveDeliveryScreen> {
  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _advance(RunitOrder order) async {
    double? itemCost;
    if (order.status == OrderStatus.accepted && !order.category.buysItems) {
      itemCost = 0; // Pickup & drop: nothing was bought.
    } else if (order.status == OrderStatus.accepted) {
      itemCost = await _askItemCost(order);
      if (itemCost == null) throw const ActionCancelled();
    }
    try {
      final updated = await ref.read(ordersRepositoryProvider).advance(order.id, itemCost: itemCost);
      HapticFeedback.mediumImpact().ignore();
      if (updated.status == OrderStatus.delivered && mounted) {
        final size = MediaQuery.sizeOf(context);
        ParticleBurst.show(context, Offset(size.width / 2, size.height * 0.35), count: 44, power: 1.7);
      }
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
  }

  Future<void> _startBuying(RunitOrder order) async {
    try {
      await ref.read(ordersRepositoryProvider).startBuying(order.id);
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
  }

  Future<double?> _askItemCost(RunitOrder order) {
    final controller = TextEditingController(
      text: order.itemBudget == 0 ? '0' : order.itemBudget.toStringAsFixed(2),
    );
    return showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          Space.xl, 0, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What did you pay?', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: Space.xs),
            Text(
              'The customer repays this in cash, plus your fee. Budget was ${ghs(order.itemBudget)}.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: Space.lg),
            RunitTextField(
              controller: controller,
              label: 'Amount spent on items',
              icon: Icons.receipt_long_outlined,
              prefixText: 'GH₵ ',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,4}(\.\d{0,2})?'))],
            ),
            const SizedBox(height: Space.lg),
            RunitButton(
              label: 'Confirm pickup',
              burst: false,
              onPressed: () => Navigator.pop(context, double.tryParse(controller.text) ?? 0),
            ),
          ],
        ),
      ),
    ).whenComplete(
      // Let the sheet finish closing before freeing the field's controller.
      () => Future<void>.delayed(const Duration(milliseconds: 500), controller.dispose),
    );
  }

  Future<void> _release(RunitOrder order) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Give this order back?'),
        content: const Text('It goes back to other runners. Do this only if you really can’t do it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Give back')),
        ],
      ),
    );
    if (ok != true) throw const ActionCancelled();
    try {
      await ref.read(ordersRepositoryProvider).release(order.id);
      widget.onDone();
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(orderProvider(widget.orderId));
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: orderAsync.when(
          loading: () => const Center(child: LiveDot(size: 14)),
          error: (e, _) => RunitErrorView(error: e, onRetry: () => ref.invalidate(orderProvider(widget.orderId))),
          data: (order) {
            if (order == null) {
              return Center(child: RunitButton(label: 'Back home', onPressed: widget.onDone));
            }
            final contact = ref.watch(orderContactProvider(order.id)).value;
            final phone = contact?.phone;
            final done = order.status == OrderStatus.delivered;
            // Parcel contacts, only while this delivery is running.
            final parcel = order.category == OrderCategory.parcel && order.status.isInProgress
                ? ref.watch(parcelPhonesProvider(order.id)).value
                : null;

            return ListView(
              padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, Space.xxl),
              children: [
                Row(
                  children: [
                    BouncyIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      background: scheme.surfaceContainerHigh,
                      onPressed: widget.onDone,
                    ),
                    const Spacer(),
                    OrderStatusPill(status: order.status),
                  ],
                ),
                const SizedBox(height: Space.lg),
                AnimatedSwitcher(
                  duration: Motion.of(context).essential(MotionTokens.emphasized),
                  child: Text(
                    switch (order.status) {
                      OrderStatus.accepted => 'Go get it',
                      OrderStatus.onTheWay => 'Head to the customer',
                      OrderStatus.arrived => 'Hand it over',
                      OrderStatus.delivered => 'Delivered. Nice run!',
                      _ => order.status.label,
                    },
                    key: ValueKey(order.status),
                    style: text.displaySmall,
                  ),
                ),
                const SizedBox(height: Space.lg),

                // Where: map, then the two stops.
                _DeliveryMap(order: order),
                const SizedBox(height: Space.md),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Stop(
                          letter: 'A',
                          color: RunitColors.amber,
                          label: order.category.form.pickupTitle,
                          value: order.pickupName ?? 'Your choice of place',
                          contactName: order.details['sender_name'] as String?,
                          contactPhone: parcel?.sender,
                          onDirections: order.hasPickupPoint
                              ? () => Launch.directions(order.pickupLat!, order.pickupLng!)
                              : null,
                        ),
                        const SizedBox(height: Space.md),
                        _Stop(
                          letter: 'B',
                          color: RunitColors.cyprus,
                          label: 'Deliver to',
                          value: [order.dropoffLabel, if (order.dropoffNote != null) order.dropoffNote!].join(' · '),
                          contactName: order.details['recipient_name'] as String?,
                          contactPhone: parcel?.recipient,
                          onDirections: () => Launch.directions(order.dropoffLat, order.dropoffLng),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.md),

                // What: the customer's answers as a checklist.
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CategoryBadge(category: order.category, size: 40),
                            const SizedBox(width: Space.md),
                            Expanded(child: Text(order.category.label, style: text.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: Space.md),
                        if (order.detailRows.isEmpty)
                          Text(order.description, style: text.bodyLarge)
                        else
                          OrderDetailsChecklist(order: order),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.md),

                // Customer.
                if (contact != null)
                  Container(
                    padding: const EdgeInsets.all(Space.lg),
                    decoration: const BoxDecoration(color: RunitColors.cyprus, borderRadius: Corners.card),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: RunitColors.mint,
                          child: Text(contact.firstName.characters.first.toUpperCase(),
                              style: text.titleMedium?.copyWith(color: RunitColors.cyprusInk)),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Text(contact.fullName,
                              style: text.titleMedium?.copyWith(color: RunitColors.sand)),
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
                  ),
                const SizedBox(height: Space.md),

                // Money.
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      children: [
                        if (order.category.buysItems)
                          _Money(order.itemCost != null ? 'Items (you paid)' : 'Items budget',
                              order.itemCost ?? order.itemBudget),
                        _Money('Your fee', order.agreedFee),
                        const Divider(height: Space.xl),
                        _Money('Collect in cash', order.amountDue, strong: true),
                        if (done && order.commission != null)
                          _Money('RunIt commission (owed)', order.commission!, muted: true),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.xl),

                // Before spending money: lock the order so it can't be cancelled.
                if (order.status == OrderStatus.accepted && order.category.buysItems) ...[
                  if (order.buyingAt == null) ...[
                    RunitButton(
                      label: 'I’m buying now',
                      icon: const Icon(Icons.shopping_cart_checkout_rounded),
                      onPressed: () => _startBuying(order),
                    ),
                    const SizedBox(height: Space.sm),
                    Text(
                      'Tap this before you pay. The customer can’t cancel after that.',
                      textAlign: TextAlign.center,
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ] else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 18, color: scheme.primary),
                        const SizedBox(width: Space.sm),
                        Flexible(
                          child: Text('You’re buying. The customer can’t cancel now.', style: text.bodyMedium),
                        ),
                      ],
                    ),
                  const SizedBox(height: Space.lg),
                ],

                // The one action for this step.
                if (!done && order.status.isInProgress)
                  SwipeToConfirm(
                    key: ValueKey(order.status),
                    label: switch (order.status) {
                      OrderStatus.accepted => order.category.buysItems ? 'Swipe: picked up' : 'Swipe: collected it',
                      OrderStatus.onTheWay => 'Swipe: I’ve arrived',
                      _ => 'Swipe: delivered · ${ghs(order.amountDue)}',
                    },
                    color: order.status == OrderStatus.arrived ? RunitColors.mint : null,
                    icon: switch (order.status) {
                      OrderStatus.accepted => Icons.shopping_bag_outlined,
                      OrderStatus.onTheWay => Icons.where_to_vote_outlined,
                      _ => Icons.check_rounded,
                    },
                    onConfirmed: () => _advance(order),
                  ),
                if (done) RunitButton(label: 'Back to orders', onPressed: widget.onDone),
                if (order.status == OrderStatus.accepted) ...[
                  const SizedBox(height: Space.md),
                  RunitButton(
                    label: 'I can’t do this one',
                    variant: RunitButtonVariant.ghost,
                    burst: false,
                    onPressed: () => _release(order),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Stop extends StatelessWidget {
  const _Stop({
    required this.letter,
    required this.color,
    required this.label,
    required this.value,
    this.contactName,
    this.contactPhone,
    this.onDirections,
  });

  final String letter;
  final Color color;
  final String label;
  final String value;
  final String? contactName;
  final String? contactPhone;
  final VoidCallback? onDirections;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final phone = contactPhone;
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Text(letter, style: text.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
              Text(value, style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
              if (contactName != null || phone != null)
                Text(
                  [?contactName, ?phone].join(' · '),
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        if (phone != null)
          BouncyIconButton(
            icon: Icons.call_rounded,
            tooltip: 'Call ${contactName ?? 'contact'}',
            color: scheme.primary,
            onPressed: () => Launch.call(phone),
          ),
        if (onDirections != null)
          BouncyIconButton(
            icon: Icons.directions_rounded,
            tooltip: 'Directions',
            color: scheme.primary,
            background: scheme.primaryContainer,
            onPressed: onDirections,
          ),
      ],
    );
  }
}

/// Small map: A, B and where I am.
class _DeliveryMap extends StatelessWidget {
  const _DeliveryMap({required this.order});

  final RunitOrder order;

  @override
  Widget build(BuildContext context) {
    final drop = LatLng(order.dropoffLat, order.dropoffLng);
    final pickup = order.hasPickupPoint ? LatLng(order.pickupLat!, order.pickupLng!) : null;
    final points = [drop, ?pickup];
    return ClipRRect(
      borderRadius: Corners.card,
      child: SizedBox(
        height: 200,
        child: FlutterMap(
          options: MapOptions(
            initialCenter: drop,
            initialZoom: 16,
            initialCameraFit: points.length > 1
                ? CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.fromLTRB(40, 70, 40, 30))
                : null,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom | InteractiveFlag.pinchMove,
            ),
          ),
          children: [
            const RunitTiles(),
            const MyLocationLayer(),
            MarkerLayer(
              markers: [
                if (pickup != null)
                  Marker(
                    point: pickup,
                    width: StopPin.width,
                    height: StopPin.height,
                    alignment: Alignment.topCenter,
                    child: StopPin(letter: 'A', color: RunitColors.amber, label: order.pickupName),
                  ),
                Marker(
                  point: drop,
                  width: StopPin.width,
                  height: StopPin.height,
                  alignment: Alignment.topCenter,
                  child: StopPin(letter: 'B', color: RunitColors.cyprus, label: order.dropoffLabel),
                ),
              ],
            ),
            const RunitMapAttribution(),
          ],
        ),
      ),
    );
  }
}

class _Money extends StatelessWidget {
  const _Money(this.label, this.value, {this.strong = false, this.muted = false});

  final String label;
  final double value;
  final bool strong;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final color = muted ? scheme.onSurfaceVariant : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant))),
          Text(ghs(value),
              style: (strong ? text.titleLarge : text.bodyLarge)
                  ?.copyWith(fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}
