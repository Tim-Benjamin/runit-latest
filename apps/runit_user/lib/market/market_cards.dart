import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'cart.dart';
import 'market_widgets.dart';

typedef OpenItem = void Function(ShopItem item, MorphOrigin? origin);
typedef OpenShop = void Function(String shopId, MorphOrigin? origin);

/// Grid card: swipeable photos, price, live counts, and a "View more"
/// button that grows into the item page.
class ItemCard extends ConsumerWidget {
  const ItemCard({super.key, required this.item, required this.onOpen, this.showShop = true});

  final ShopItem item;
  final OpenItem onOpen;
  final bool showShop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final e = watchItemEngagement(ref, item);
    final inCart = ref.watch(cartProvider.select((c) => c.qtyOf(item.id)));
    final off = item.percentOff;

    Future<void> like() => ref.read(engagementProvider.notifier).toggleLike('item', item.id, e);

    return Container(
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark ? RunitColors.cyprusDeep : RunitColors.paper,
        borderRadius: Corners.card,
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 18, offset: Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PhotoCarousel(
                  images: item.images,
                  dotsBottom: 8,
                  onTap: (_) => onOpen(item, null),
                  onDoubleTap: e.liked ? null : () => like().ignore(),
                ),
                if (!item.canOrder)
                  IgnorePointer(
                    child: ColoredBox(
                      color: const Color(0x66000000),
                      child: Center(
                        child: _Tag(label: item.inStock ? 'Shop closed' : 'Out of stock', dark: true),
                      ),
                    ),
                  ),
                if (off != null || item.isFeatured)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: IgnorePointer(
                      child: off != null ? _Tag(label: '−$off%', color: RunitColors.mint) : const _Tag(label: '★ Top pick', color: RunitColors.amber),
                    ),
                  ),
                Positioned(top: 2, right: 2, child: LikeHeart(liked: e.liked, onTap: like, onPhoto: true, size: 22)),
                if (inCart > 0)
                  Positioned(
                    bottom: 8,
                    right: 8,
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(inCart),
                      tween: Tween(begin: 0.6, end: 1),
                      duration: Motion.of(context).essential(const Duration(milliseconds: 500)),
                      curve: Curves.elasticOut,
                      builder: (_, s, child) => Transform.scale(scale: s, child: child),
                      child: _Tag(label: '$inCart in cart', color: RunitColors.cyprus, fg: RunitColors.sand),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.md, Space.sm + 2, Space.md, Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                  if (showShop) ...[
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        ShopLogo(name: item.shopName, url: item.shopLogoUrl, size: 16),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(item.shopName,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: Space.xs),
                  PriceTag(item: item),
                  const Spacer(),
                  EngagementRow(views: e.views, likes: e.likes, liked: e.liked, size: 11),
                  const SizedBox(height: Space.sm),
                  ViewMoreButton(onOpen: (origin) => onOpen(item, origin)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two (or more, on wide screens) columns of [ItemCard]s, sized so the
/// square photo plus the details always fit.
class ItemGrid extends StatelessWidget {
  const ItemGrid({super.key, required this.items, required this.onOpen, this.showShop = true, this.revealKey = ''});

  final List<ShopItem> items;
  final String revealKey;
  final OpenItem onOpen;
  final bool showShop;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final cross = constraints.crossAxisExtent;
        final cols = (cross / 220).floor().clamp(2, 5);
        final w = (cross - (cols - 1) * Space.md) / cols;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: Space.md,
            crossAxisSpacing: Space.md,
            mainAxisExtent: w + (showShop ? 180 : 160) * scale,
          ),
          itemCount: items.length,
          // Cards pop in row by row as they scroll into view; [revealKey]
          // changes with the filter so a new list pops in again.
          itemBuilder: (_, i) => PopIn(
            key: ValueKey('$revealKey/${items[i].id}'),
            delay: MotionTokens.stagger * ((i % cols) + (i < cols * 2 ? i ~/ cols * 2 : 0)),
            child: ItemCard(item: items[i], onOpen: onOpen, showShop: showShop),
          ),
        );
      },
    );
  }
}

/// The pill that becomes the item page (container transform).
/// Full width by default; [compact] sizes it to its label.
class ViewMoreButton extends StatelessWidget {
  const ViewMoreButton({super.key, required this.onOpen, this.label = 'View more', this.compact = false});

  final ValueChanged<MorphOrigin?> onOpen;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(label, style: const TextStyle(color: RunitColors.sand, fontWeight: FontWeight.w800, fontSize: 13)),
        const SizedBox(width: 4),
        const Icon(Icons.arrow_outward_rounded, color: RunitColors.mint, size: 16),
      ],
    );
    return Builder(
      builder: (bctx) => PressableScale(
        pressedScale: 0.94,
        child: Material(
          color: RunitColors.cyprus,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () {
              HapticFeedback.selectionClick();
              onOpen(MorphOrigin.fromContext(bctx, color: RunitColors.cyprus));
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 8, vertical: 8),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, this.color, this.fg, this.dark = false});

  final String label;
  final Color? color;
  final Color? fg;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: dark ? const Color(0xCC000000) : color,
        borderRadius: Corners.pill,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: fg ?? (dark ? Colors.white : RunitColors.cyprusInk),
        ),
      ),
    );
  }
}

/// Hero tags shared by the shop card and the shop page, so the cover and
/// logo fly into place when a shop opens.
String shopCoverTag(String id) => 'shop-cover-$id';
String shopLogoTag(String id) => 'shop-logo-$id';

/// The shop's cover photo, or a branded gradient with its emoji.
class ShopCover extends StatelessWidget {
  const ShopCover({super.key, required this.shop, this.emojiSize = 40});

  final Shop shop;
  final double emojiSize;

  @override
  Widget build(BuildContext context) {
    if (shop.coverUrl != null) return NetPhoto(shop.coverUrl);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [RunitColors.cyprus, RunitColors.cyprusInk],
        ),
      ),
      child: Center(
        child: FittedBox(child: Text(shop.kind.emoji, style: TextStyle(fontSize: emojiSize))),
      ),
    );
  }
}

/// Wide shop card: cover, logo, name, open state, counts.
class ShopCard extends ConsumerWidget {
  const ShopCard({super.key, required this.shop, required this.onOpen, this.width = 260});

  final Shop shop;
  final OpenShop onOpen;
  final double width;

  /// Card height for the current text size (so nothing overflows).
  static double heightFor(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8);
    return coverHeight + 24 + 66 * scale + 14;
  }

  static const coverHeight = 112.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final e = watchShopEngagement(ref, shop);
    final surface = theme.brightness == Brightness.dark ? RunitColors.cyprusDeep : RunitColors.paper;

    return PressableScale(
      pressedScale: 0.97,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onOpen(shop.id, null);
        },
        child: Container(
          width: width,
          decoration: BoxDecoration(
            color: surface,
            borderRadius: Corners.card,
            boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 18, offset: Offset(0, 6))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: coverHeight,
                child: Stack(
                  clipBehavior: Clip.none,
                  fit: StackFit.expand,
                  children: [
                    Hero(tag: shopCoverTag(shop.id), child: ShopCover(shop: shop)),
                    Positioned(top: 8, right: 8, child: _OpenPill(open: shop.isOpen)),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.md, Space.sm + 2, Space.md, Space.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Hero(
                        tag: shopLogoTag(shop.id),
                        child: ShopLogo(name: shop.name, url: shop.logoUrl, size: 40),
                      ),
                      const SizedBox(width: Space.sm + 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(shop.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            Text(
                              [shop.kind.label, if (shop.locationLabel != null) shop.locationLabel!].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 6),
                            EngagementRow(views: e.views, likes: e.likes, liked: e.liked, size: 11),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OpenPill extends StatelessWidget {
  const _OpenPill({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 3, 9, 3),
      decoration: const BoxDecoration(color: Color(0xCC00211E), borderRadius: Corners.pill),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (open) const LiveDot(size: 6) else const Padding(
            padding: EdgeInsets.all(6),
            child: CircleAvatar(radius: 3, backgroundColor: RunitColors.coral),
          ),
          Text(open ? 'Open' : 'Closed',
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

/// Floating "3 items · GH₵ 75.00 · View cart" bar.
class CartBar extends ConsumerWidget {
  const CartBar({super.key, required this.onOpen, this.bottom = 0});

  final VoidCallback onOpen;
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final motion = Motion.of(context);
    return AnimatedSlide(
      offset: cart.isEmpty ? const Offset(0, 2) : Offset.zero,
      duration: motion.essential(MotionTokens.emphasized),
      curve: cart.isEmpty ? MotionTokens.exitCurve : Curves.easeOutBack,
      child: AnimatedOpacity(
        opacity: cart.isEmpty ? 0 : 1,
        duration: motion.essential(MotionTokens.standard),
        child: Padding(
          padding: EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, bottom),
          child: PressableScale(
            pressedScale: 0.97,
            child: Material(
              color: RunitColors.mint,
              borderRadius: Corners.pill,
              elevation: 8,
              shadowColor: const Color(0x55000000),
              child: InkWell(
                borderRadius: Corners.pill,
                onTap: cart.isEmpty ? null : onOpen,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 18, 8),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(color: RunitColors.cyprusInk, shape: BoxShape.circle),
                        child: Center(
                          child: RollingCount(
                            value: cart.count,
                            style: const TextStyle(color: RunitColors.mint, fontWeight: FontWeight.w900, fontSize: 15),
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('View cart', style: TextStyle(fontWeight: FontWeight.w900, color: RunitColors.cyprusInk, fontSize: 15)),
                            Text(cart.shopName ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Color(0xCC00211E), fontSize: 12, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                      Text(ghs(cart.total),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: RunitColors.cyprusInk,
                            fontSize: 16,
                            fontFeatures: [FontFeature.tabularFigures()],
                          )),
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
