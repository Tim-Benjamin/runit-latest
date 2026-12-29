import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'cart.dart';
import 'cart_fly.dart';
import 'market_widgets.dart';
import 'storefront.dart';

typedef OpenItem = void Function(ShopItem item, MorphOrigin? origin);
typedef OpenShop = void Function(String shopId, MorphOrigin? origin);

const _photoRadius = 18.0;

Color _paper(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? RunitColors.cyprusDeep : RunitColors.paper;

// ── Shops ──────────────────────────────────────────────────────────────────

/// A shop on the street: awning, window, name, open or shut, likes.
/// Opens by growing into the shop page.
class StorefrontCard extends ConsumerWidget {
  const StorefrontCard({super.key, required this.shop, required this.onOpen, required this.width, this.delay = Duration.zero});

  final Shop shop;
  final OpenShop onOpen;
  final double width;
  final Duration delay;

  static const _front = 130.0;

  /// Card height for the current text size (so nothing overflows).
  static double heightFor(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return _front + 26 + 46 * scale;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final e = watchShopEngagement(ref, shop);
    final paper = _paper(context);
    final awning = shop.isOpen ? 36.0 : 18.0;

    return Semantics(
      button: true,
      label: '${shop.name}, ${shop.isOpen ? 'open' : 'closed'}',
      child: PressableScale(
        pressedScale: 0.97,
        child: Builder(
          builder: (card) => GestureDetector(
            onTap: () => onOpen(shop.id, MorphOrigin.fromContext(card, color: paper, radius: _photoRadius)),
            child: Container(
              width: width,
              decoration: BoxDecoration(color: paper, borderRadius: BorderRadius.circular(_photoRadius)),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: _front,
                    child: Stack(
                      children: [
                        Positioned(
                          left: 10,
                          right: 10,
                          top: awning - 12,
                          bottom: 0,
                          child: ClipRRect(
                            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ShopWindow(shop: shop, photo: NetPhoto.new),
                                if (!shop.isOpen) const Shutter(),
                              ],
                            ),
                          ),
                        ),
                        Awning(color: shopColor(shop.id), height: awning, delay: delay),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shop.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 4,
                                backgroundColor: shop.isOpen ? context.statusColors.live : RunitColors.coral,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  shop.isOpen ? 'Open' : 'Closed',
                                  maxLines: 1,
                                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ),
                              const Icon(Icons.favorite_rounded, size: 14, color: heartPink),
                              const SizedBox(width: 4),
                              RollingCount(
                                value: e.likes,
                                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Items ──────────────────────────────────────────────────────────────────

/// Grid item: one clean photo with a like and an add button, then the facts.
class ItemCard extends ConsumerWidget {
  const ItemCard({super.key, required this.item, required this.onOpen});

  final ShopItem item;
  final OpenItem onOpen;

  /// Height of the text under the photo.
  static double textHeight(BuildContext context) =>
      14 + 84 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final e = watchItemEngagement(ref, item);
    final quiet = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ItemPhoto(item: item, onOpen: onOpen),
              Positioned(
                top: 2,
                right: 2,
                child: LikeHeart(
                  liked: e.liked,
                  onPhoto: true,
                  onTap: () => ref.read(engagementProvider.notifier).toggleLike('item', item.id, e),
                ),
              ),
              Positioned(right: 8, bottom: 8, child: AddStepper(item: item)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        PriceTag(item: item),
        Text(item.shopName, maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet),
        LikesAndViews(engagement: e),
      ],
    );
  }
}

/// The tappable photo: grows into the item page.
class ItemPhoto extends StatelessWidget {
  const ItemPhoto({super.key, required this.item, required this.onOpen});

  final ShopItem item;
  final OpenItem onOpen;

  @override
  Widget build(BuildContext context) {
    final off = item.percentOff;
    final label = !item.inStock
        ? 'Out of stock'
        : !item.shopIsOpen
            ? 'Shop closed'
            : off != null
                ? '−$off%'
                : null;
    return Semantics(
      button: true,
      label: item.name,
      child: Builder(
        builder: (photo) => GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onOpen(item, MorphOrigin.fromContext(photo, color: shopTint(item.shopId), radius: _photoRadius));
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_photoRadius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetPhoto(item.images.firstOrNull, icon: item.shopKind.icon),
                if (!item.canOrder) const ColoredBox(color: Color(0x59000000)),
                if (label != null)
                  Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      margin: const EdgeInsets.all(8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: item.canOrder ? RunitColors.mint : RunitColors.ink,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: item.canOrder ? RunitColors.cyprusInk : RunitColors.sand,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ♥ 126  730 views
class LikesAndViews extends StatelessWidget {
  const LikesAndViews({super.key, required this.engagement});

  final Engagement engagement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return Row(
      children: [
        const Icon(Icons.favorite_rounded, size: 13, color: heartPink),
        const SizedBox(width: 4),
        RollingCount(value: engagement.likes, style: style),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            '${compactCount(engagement.views)} views',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }
}

/// Two (or more, on wide screens) columns of [ItemCard]s.
class ItemGrid extends StatelessWidget {
  const ItemGrid({super.key, required this.items, required this.onOpen, this.revealKey = ''});

  final List<ShopItem> items;
  final String revealKey;
  final OpenItem onOpen;

  @override
  Widget build(BuildContext context) {
    final below = ItemCard.textHeight(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final cross = constraints.crossAxisExtent;
        final cols = (cross / 220).floor().clamp(2, 5);
        final w = (cross - (cols - 1) * Space.md) / cols;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: Space.lg,
            crossAxisSpacing: Space.md,
            mainAxisExtent: w + below,
          ),
          itemCount: items.length,
          itemBuilder: (_, i) {
            final card = ItemCard(item: items[i], onOpen: onOpen);
            // Only the first rows rise in; the rest is simply there when you
            // scroll to it. [revealKey] changes with the filter.
            return i < cols * 3
                ? FadeSlideIn(
                    key: ValueKey('$revealKey/${items[i].id}'),
                    delay: Duration(milliseconds: 60 * i.clamp(0, 5)),
                    duration: const Duration(milliseconds: 420),
                    offset: const Offset(0, 26),
                    child: card,
                  )
                : KeyedSubtree(key: ValueKey('$revealKey/${items[i].id}'), child: card);
          },
        );
      },
    );
  }
}

/// One item, full width: words on the left, photo and add button right.
/// Inside a shop, and wherever there are too few items to fill a grid.
class MenuRow extends ConsumerWidget {
  const MenuRow({super.key, required this.item, required this.onOpen, this.showShop = false});

  final ShopItem item;
  final OpenItem onOpen;

  /// Names the shop. Off inside a shop, where it is already the title.
  final bool showShop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final about = (item.description ?? '').trim();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: Space.lg),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onOpen(item, null),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleMedium),
                  if (showShop)
                    Text(
                      item.shopName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  if (about.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      about,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 6),
                  PriceTag(item: item),
                  const SizedBox(height: 4),
                  LikesAndViews(engagement: watchItemEngagement(ref, item)),
                ],
              ),
            ),
          ),
          const SizedBox(width: Space.lg),
          SizedBox(
            width: 128,
            height: 116,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ItemPhoto(item: item, onOpen: onOpen),
                Positioned(right: 4, bottom: 4, child: AddStepper(item: item)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The + button. Stretches into − 2 + once the item is in the cart.
class AddStepper extends ConsumerWidget {
  const AddStepper({super.key, required this.item});

  final ShopItem item;

  static const _h = 44.0;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    HapticFeedback.lightImpact().ignore();
    final box = context.findRenderObject();
    final from = box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    final ok = await addToCart(context, ref, item);
    if (ok && from != null && context.mounted) {
      flyToCart(context, from: from, photo: item.images.firstOrNull);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!item.canOrder) return const SizedBox.shrink();
    final qty = ref.watch(cartProvider.select((c) => c.qtyOf(item.id)));
    final motion = Motion.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? RunitColors.mint : RunitColors.cyprus;
    final fg = dark ? RunitColors.cyprusInk : Colors.white;
    final on = qty > 0;
    final full = qty >= CartNotifier.maxQty;

    Widget button(IconData icon, String label, VoidCallback? onTap) => Semantics(
          button: true,
          label: label,
          child: InkResponse(
            onTap: onTap,
            radius: 24,
            child: SizedBox(
              width: _h,
              height: _h,
              child: PressableScale(
                pressedScale: 0.8,
                haptics: false,
                child: Icon(icon, size: 24, color: onTap == null ? fg.withValues(alpha: 0.4) : fg),
              ),
            ),
          ),
        );

    return AnimatedContainer(
      duration: motion.essential(MotionTokens.standard),
      curve: const Cubic(0.2, 1.3, 0.4, 1),
      width: on ? 116 : _h,
      height: _h,
      decoration: BoxDecoration(color: bg, borderRadius: Corners.pill),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Positioned(
              right: _h,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !on,
                child: ExcludeSemantics(
                  excluding: !on,
                  child: AnimatedOpacity(
                    opacity: on ? 1 : 0,
                    duration: motion.essential(MotionTokens.quick),
                    child: Row(
                      children: [
                        button(Icons.remove_rounded, 'Remove one ${item.name}', () {
                          HapticFeedback.selectionClick();
                          ref.read(cartProvider.notifier).setQty(item.id, qty - 1);
                        }),
                        SizedBox(
                          width: 28,
                          child: Center(
                            child: MediaQuery.withNoTextScaling(
                              child: RollingCount(
                                // Keeps showing 1 while it folds away.
                                value: on ? qty : 1,
                                style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: button(Icons.add_rounded, 'Add ${item.name}', full ? null : () => _add(context, ref)),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Cart ───────────────────────────────────────────────────────────────────

class _CartCount extends StatelessWidget {
  const _CartCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return CartTarget(
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: RunitColors.cyprusInk, shape: BoxShape.circle),
        child: MediaQuery.withNoTextScaling(
          child: RollingCount(
            value: count,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
          ),
        ),
      ),
    );
  }
}

/// Round cart button that sits beside the navigation pill on Home and Shop.
class CartNavButton extends ConsumerWidget {
  const CartNavButton({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(cartProvider.select((c) => c.count));
    return Semantics(
      button: true,
      label: 'View cart, $count items',
      child: PressableScale(
        child: Material(
          color: RunitColors.mint,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onOpen,
            child: Center(child: _CartCount(count: count)),
          ),
        ),
      ),
    );
  }
}

/// "2 · View cart · GH₵ 75.00", at the bottom of a shop.
class CartBar extends ConsumerWidget {
  const CartBar({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final motion = Motion.of(context);
    const ink = TextStyle(fontWeight: FontWeight.w800, color: RunitColors.cyprusInk, fontSize: 16);
    return IgnorePointer(
      ignoring: cart.isEmpty,
      child: AnimatedSlide(
        offset: cart.isEmpty ? const Offset(0, 2.4) : Offset.zero,
        duration: motion.essential(const Duration(milliseconds: 450)),
        curve: cart.isEmpty ? MotionTokens.exitCurve : const Cubic(0.2, 1.25, 0.4, 1),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: PressableScale(
            pressedScale: 0.97,
            child: Material(
              color: RunitColors.mint,
              borderRadius: Corners.pill,
              elevation: 6,
              shadowColor: const Color(0x55000000),
              child: InkWell(
                borderRadius: Corners.pill,
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 20, 10),
                  child: Row(
                    children: [
                      _CartCount(count: cart.count),
                      const SizedBox(width: Space.md),
                      const Expanded(child: Text('View cart', maxLines: 1, overflow: TextOverflow.ellipsis, style: ink)),
                      Text(ghs(cart.total), style: ink.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks before swapping one shop's cart for another's.
Future<bool> confirmNewCart(BuildContext context, String currentShop, String newShop) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final text = Theme.of(context).textTheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Start a new cart?', style: text.headlineSmall),
              const SizedBox(height: Space.sm),
              Text(
                'Your cart has items from $currentShop. A runner picks up from one shop per order, '
                'so adding this will clear it and start a cart from $newShop.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: Space.xl),
              RunitButton(label: 'Start new cart', icon: const Icon(Icons.add_shopping_cart_rounded), onPressed: () => Navigator.pop(context, true)),
              const SizedBox(height: Space.sm),
              RunitButton(label: 'Keep my cart', variant: RunitButtonVariant.secondary, burst: false, onPressed: () => Navigator.pop(context, false)),
            ],
          ),
        ),
      );
    },
  );
  return ok ?? false;
}

/// Adds to the cart, asking first if it belongs to another shop.
Future<bool> addToCart(BuildContext context, WidgetRef ref, ShopItem item, {int qty = 1, String? note}) async {
  final cart = ref.read(cartProvider.notifier);
  if (cart.add(item, qty: qty, note: note) == CartAdd.added) return true;
  final current = ref.read(cartProvider).shopName ?? 'another shop';
  if (!context.mounted) return false;
  if (!await confirmNewCart(context, current, item.shopName)) return false;
  cart.add(item, qty: qty, note: note, replace: true);
  return true;
}
