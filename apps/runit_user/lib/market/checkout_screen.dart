import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import '../orders/map_picker_screen.dart' show MapPickRequest;
import 'cart.dart';
import 'market_widgets.dart';

/// Cart + checkout in one page: lines, drop-off, fee, place order.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.onClose,
    required this.onPickLocation,
    required this.onPlaced,
    required this.onBrowse,
  });

  final VoidCallback onClose;
  final Future<PickedLocation?> Function(MapPickRequest request) onPickLocation;
  final ValueChanged<RunitOrder> onPlaced;
  final VoidCallback onBrowse;

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _form = GlobalKey<FormState>();
  final _room = TextEditingController();
  final _note = TextEditingController();
  PickedLocation? _drop;
  OrderQuote? _quote;
  Object? _quoteError;
  bool _quoting = false;
  bool _placed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initDropoff());
  }

  @override
  void dispose() {
    _room.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _initDropoff() async {
    LatLngRecord? here = await DeviceLocation.lastKnown();
    try {
      here = await DeviceLocation.current();
    } catch (_) {}
    if (here == null) {
      final campus = await ref.read(myCampusProvider.future);
      if (campus != null) here = (lat: campus.centerLat, lng: campus.centerLng);
    }
    if (!mounted || here == null || _drop != null) return;
    final spot = here;
    setState(() => _drop = PickedLocation(lat: spot.lat, lng: spot.lng, nearby: 'Your current location'));
    unawaited(_requote());
    final label = await ref.read(placesRepositoryProvider).labelFor(spot.lat, spot.lng);
    if (!mounted || label == null || _drop?.lat != spot.lat) return;
    setState(() => _drop = PickedLocation(lat: spot.lat, lng: spot.lng, nearby: label));
  }

  Future<void> _requote() async {
    final drop = _drop;
    final shopId = ref.read(cartProvider).shopId;
    if (drop == null || shopId == null) return;
    setState(() => _quoting = true);
    try {
      final shop = await ref.read(marketShopProvider(shopId).future);
      final q = await ref.read(ordersRepositoryProvider).quote(
            dropoffLat: drop.lat,
            dropoffLng: drop.lng,
            pickupLat: shop?.lat,
            pickupLng: shop?.lng,
          );
      if (!mounted) return;
      setState(() {
        _quote = q;
        _quoteError = null;
        _quoting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _quote = null;
        _quoteError = e;
        _quoting = false;
      });
    }
  }

  Future<void> _pickDrop() async {
    HapticFeedback.selectionClick().ignore();
    final campus = ref.read(myCampusProvider).value;
    final result = await widget.onPickLocation(MapPickRequest(
      title: 'Search delivery place',
      lat: _drop?.lat ?? campus?.centerLat ?? 5.1158,
      lng: _drop?.lng ?? campus?.centerLng ?? -1.2908,
      confirmLabel: 'Deliver here',
      pinLetter: 'B',
    ));
    if (result == null || !mounted) return;
    setState(() {
      _drop = result;
      if (_room.text.trim().isEmpty && result.label != null) _room.text = result.label!;
      if (_note.text.trim().isEmpty && result.note != null) _note.text = result.note!;
    });
    unawaited(_requote());
  }

  void _snack(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _place() async {
    FocusScope.of(context).unfocus();
    final cart = ref.read(cartProvider);
    final drop = _drop;
    if (cart.isEmpty) throw const ActionCancelled();
    if (drop == null || _quote == null) {
      _snack(_quoteError != null ? friendlyError(_quoteError!) : 'Pick where to deliver first');
      throw const AuthValidationFailed();
    }
    if (!(_form.currentState?.validate() ?? false)) throw const AuthValidationFailed();
    try {
      final order = await ref.read(marketRepositoryProvider).createShopOrder(
            shopId: cart.shopId!,
            lines: [for (final l in cart.lines) (itemId: l.item.id, qty: l.qty, note: l.note)],
            dropoffLabel: _room.text.trim(),
            dropoffNote: _note.text.trim().isEmpty ? null : _note.text.trim(),
            dropoffLat: drop.lat,
            dropoffLng: drop.lng,
          );
      _placed = true;
      Future<void>.delayed(const Duration(milliseconds: 950), () {
        ref.read(cartProvider.notifier).clear();
        if (mounted) widget.onPlaced(order);
      });
    } catch (e) {
      _snack(friendlyError(e));
      ref.invalidate(marketItemsProvider);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final motion = Motion.of(context);
    final quote = _quote;
    final fee = quote?.suggestedFee;
    final overCap = quote != null && cart.total > quote.itemCap;

    // Re-quote if the cart switched shops while this page was open.
    ref.listen(cartProvider.select((c) => c.shopId), (a, b) {
      if (a != b && b != null) unawaited(_requote());
    });

    final paper = theme.brightness == Brightness.dark ? scheme.surface : RunitColors.paper;

    return Scaffold(
      backgroundColor: paper,
      appBar: AppBar(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: theme.brightness == Brightness.dark ? lightStatusIcons : darkStatusIcons,
        leading: IconButton(
          onPressed: widget.onClose,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          tooltip: 'Close',
        ),
        actions: [
          if (!cart.isEmpty)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Empty your cart?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
                      TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Empty it')),
                    ],
                  ),
                );
                if (ok ?? false) ref.read(cartProvider.notifier).clear();
              },
              child: const Text('Clear'),
            ),
        ],
      ),
      body: AnimatedSwitcher(
        duration: motion.essential(MotionTokens.standard),
        child: cart.isEmpty && !_placed
            ? _EmptyCart(onBrowse: widget.onBrowse)
            : Form(
                key: _form,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, MediaQuery.paddingOf(context).bottom + 120),
                  children: [
                    Text('Your cart', style: text.headlineLarge),
                    const SizedBox(height: Space.lg),

                    // ── Shop ──
                    Row(
                      children: [
                        ShopLogo(name: cart.shopName ?? '', url: cart.shopLogoUrl, size: 36),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(cart.shopName ?? '', style: text.titleMedium),
                              Text('A runner picks this up and brings it to you',
                                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.lg),

                    // ── Lines ──
                    for (final l in cart.lines)
                      _CartLineTile(
                        key: ValueKey(l.item.id),
                        line: l,
                        onQty: (q) => ref.read(cartProvider.notifier).setQty(l.item.id, q),
                      ),
                    const SizedBox(height: Space.lg),

                    // ── Drop-off ──
                    Text('Deliver to', style: text.titleLarge),
                    const SizedBox(height: Space.sm),
                    PressableScale(
                      pressedScale: 0.98,
                      child: Material(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: Corners.card,
                        child: InkWell(
                          borderRadius: Corners.card,
                          onTap: _pickDrop,
                          child: Padding(
                            padding: const EdgeInsets.all(Space.lg),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: const BoxDecoration(color: RunitColors.cyprus, shape: BoxShape.circle),
                                  child: const Icon(Icons.location_on_rounded, color: RunitColors.mint),
                                ),
                                const SizedBox(width: Space.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(_drop?.display ?? 'Finding you…',
                                          maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                                      Text('Tap to search or move the pin',
                                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    RunitTextField(
                      controller: _room,
                      label: 'Hall / hostel and room',
                      hintText: 'e.g. Valco Hall, Block B, Rm 214',
                      icon: Icons.apartment_rounded,
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => v.trim().length < 2 ? 'Where exactly should they bring it?' : null,
                    ),
                    const SizedBox(height: Space.sm),
                    RunitTextField(
                      controller: _note,
                      label: 'Note for the runner (optional)',
                      hintText: 'e.g. Call when you’re at the gate',
                      icon: Icons.sticky_note_2_outlined,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    const SizedBox(height: Space.xl),

                    // ── Totals ──
                    Container(
                      padding: const EdgeInsets.all(Space.lg),
                      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: Corners.card),
                      child: Column(
                        children: [
                          _TotalRow(label: 'Items', value: ghs(cart.total)),
                          const SizedBox(height: Space.sm),
                          _TotalRow(
                            label: quote == null ? 'Delivery' : 'Delivery · ${distanceLabel(quote.distanceM)}',
                            value: _quoting
                                ? '…'
                                : fee == null
                                    ? '—'
                                    : ghs(fee),
                          ),
                          const Divider(height: Space.xl),
                          _TotalRow(label: 'Pay on delivery', value: fee == null ? '—' : ghs(cart.total + fee), strong: true),
                          const SizedBox(height: Space.sm),
                          Text(
                            'The runner pays the shop, then you pay them in cash when it arrives. '
                            'They may offer a different delivery fee once; you can accept or decline.',
                            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          if (overCap) ...[
                            const SizedBox(height: Space.md),
                            Text(
                              'This cart is above your limit of ${ghs(quote.itemCap)} for now. Remove something, or complete a few orders to raise it.',
                              style: text.bodySmall?.copyWith(color: RunitColors.coral, fontWeight: FontWeight.w700),
                            ),
                          ],
                          if (_quoteError != null) ...[
                            const SizedBox(height: Space.md),
                            Text(friendlyError(_quoteError!),
                                style: text.bodySmall?.copyWith(color: RunitColors.coral, fontWeight: FontWeight.w700)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
      bottomNavigationBar: cart.isEmpty && !_placed
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, Space.md),
              child: RunitButton(
                label: fee == null ? 'Place order' : 'Place order · ${ghs(cart.total + fee)}',
                icon: const Icon(Icons.bolt_rounded),
                onPressed: overCap ? null : _place,
              ),
            ),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  const _CartLineTile({super.key, required this.line, required this.onQty});

  final CartLine line;
  final ValueChanged<int> onQty;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey('d-${line.item.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onQty(0),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Space.xl),
        decoration: const BoxDecoration(color: RunitColors.coral, borderRadius: Corners.card),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(width: 64, height: 64, child: NetPhoto(line.item.images.firstOrNull)),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                  Text(ghs(line.total), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w800, color: scheme.primary)),
                  if ((line.note ?? '').isNotEmpty)
                    Text('“${line.note}”', maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            QtyStepper(value: line.qty, onChanged: onQty, min: 0, compact: true),
          ],
        ),
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.label, required this.value, this.strong = false});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final style = strong ? text.titleMedium?.copyWith(fontWeight: FontWeight.w900) : text.bodyMedium;
    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        AnimatedSwitcher(
          duration: Motion.of(context).essential(MotionTokens.quick),
          child: Text(value, key: ValueKey(value), style: style?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ],
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart({required this.onBrowse});

  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shopping_bag_outlined, size: 64, color: scheme.onSurfaceVariant),
            const SizedBox(height: Space.md),
            Text('Your cart is empty', style: text.titleLarge),
            const SizedBox(height: Space.xs),
            Text('Add something from a campus shop.', style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: Space.xl),
            RunitButton(label: 'Browse the Marketplace', icon: const Icon(Icons.storefront_rounded), burst: false, onPressed: onBrowse),
          ],
        ),
      ),
    );
  }
}
