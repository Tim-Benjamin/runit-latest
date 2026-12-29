import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import '../market/market_cards.dart';
import '../orders/orders_list_screen.dart' show OpenOrder, OrderCard;

/// Customer home: live orders on top, then "Get anything" categories.
class UserHomeScreen extends ConsumerWidget {
  const UserHomeScreen({
    super.key,
    required this.profile,
    required this.onNewOrder,
    required this.onOpenOrder,
    required this.onOpenAccount,
    required this.onOpenMarket,
    required this.onOpenItem,
    required this.onOpenShop,
  });

  final Profile profile;
  final ValueChanged<OrderCategory> onNewOrder;
  final OpenOrder onOpenOrder;
  final VoidCallback onOpenAccount;
  final VoidCallback onOpenMarket;
  final OpenItem onOpenItem;
  final OpenShop onOpenShop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final campus = ref.watch(myCampusProvider).value;
    final active = ref.watch(myOrdersProvider).value?.where((o) => o.status.isActive).toList() ?? const [];
    const step = MotionTokens.stagger;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, RunitNavScaffold.bottomSpace(context)),
          children: [
            // ── Top bar ──
            Row(
              children: [
                const RunitWordmark(size: 26),
                const Spacer(),
                PressableScale(
                  child: GestureDetector(onTap: onOpenAccount, child: _Avatar(profile: profile)),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),

            // ── Statuses (posted from the admin dashboard) ──
            const StatusRingsBar(padding: EdgeInsets.zero),

            // ── Greeting ──
            FadeSlideIn(child: Text('Hey ${profile.firstName},', style: text.displaySmall)),
            const SizedBox(height: Space.xs),
            FadeSlideIn(
              delay: step,
              child: Text(
                'What do you need on campus today?',
                style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            if (campus != null) ...[
              const SizedBox(height: Space.lg),
              FadeSlideIn(
                delay: step * 2,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: Corners.pill,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const LiveDot(size: 7),
                        Text(
                          '${campus.code} · ${campus.city}',
                          style: text.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: Space.xl),

            // ── Announcements ──
            const AnnouncementBanners(inset: 0),

            // ── Live orders ──
            AnimatedSize(
              duration: Motion.of(context).essential(MotionTokens.emphasized),
              curve: MotionTokens.emphasizedCurve,
              alignment: Alignment.topCenter,
              child: active.isEmpty
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('In progress', style: text.titleLarge),
                        const SizedBox(height: Space.md),
                        for (final o in active)
                          Padding(
                            key: ValueKey(o.id),
                            padding: const EdgeInsets.only(bottom: Space.md),
                            child: OrderCard(order: o, highlight: true, onOpen: (origin) => onOpenOrder(o, origin)),
                          ),
                        const SizedBox(height: Space.lg),
                      ],
                    ),
            ),

            // ── Hero (only when nothing is in progress) ──
            if (active.isEmpty) ...[
              FadeSlideIn(
                delay: step * 3,
                child: PressableScale(
                  pressedScale: 0.98,
                  child: GestureDetector(
                    onTap: () => onNewOrder(OrderCategory.groceries),
                    child: ClipRRect(
                      borderRadius: Corners.card,
                      child: Container(
                        color: RunitColors.cyprus,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 160, child: CampusRouteAnimation()),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Send a runner',
                                          style: text.headlineSmall?.copyWith(color: RunitColors.sand),
                                        ),
                                        const SizedBox(height: Space.xs),
                                        Text(
                                          'Anything on campus, brought to your door.',
                                          style: text.bodyMedium?.copyWith(
                                            color: RunitColors.sand.withValues(alpha: 0.75),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: const BoxDecoration(
                                      color: RunitColors.mint,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.arrow_forward_rounded, color: RunitColors.cyprusInk),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Space.xl),
            ],

            // ── Categories ──
            FadeSlideIn(delay: step * 4, child: Text('Get anything', style: text.titleLarge)),
            const SizedBox(height: Space.md),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: Space.md,
              crossAxisSpacing: Space.md,
              childAspectRatio: 1.25,
              children: [
                for (final (i, c) in OrderCategory.requestable.indexed)
                  FadeSlideIn(
                    delay: step * (5 + i),
                    child: _CategoryTile(category: c, onTap: () => onNewOrder(c)),
                  ),
              ],
            ),

            // ── Marketplace teaser ──
            _MarketTeaser(onOpenMarket: onOpenMarket, onOpenItem: onOpenItem, onOpenShop: onOpenShop),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final url = profile.avatarUrl;
    return CircleAvatar(
      radius: 20,
      backgroundColor: RunitColors.cyprus,
      foregroundImage: url == null ? null : NetworkImage(url),
      child: Text(
        profile.firstName.characters.first.toUpperCase(),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(color: RunitColors.sand),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.onTap});

  final OrderCategory category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return PressableScale(
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: Corners.card,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          borderRadius: Corners.card,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Flies into the order form's header.
                Hero(
                  tag: 'category-${category.name}',
                  child: CategoryBadge(category: category, size: 52),
                ),
                const SizedBox(height: Space.sm),
                Text(category.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                Text(category.tagline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Shop tab in short: its storefronts, then a few top picks.
/// Same cards as the Shop tab, so an item can be added right from Home.
class _MarketTeaser extends ConsumerWidget {
  const _MarketTeaser({required this.onOpenMarket, required this.onOpenItem, required this.onOpenShop});

  final VoidCallback onOpenMarket;
  final OpenItem onOpenItem;
  final OpenShop onOpenShop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shops = ref.watch(marketShopsProvider((kind: null, search: null))).value ?? const <Shop>[];
    final featured =
        ref.watch(marketItemsProvider((shopId: null, kind: null, search: null, featured: true))).value ?? const <ShopItem>[];
    final popular = featured.length >= 3
        ? const <ShopItem>[]
        : ref.watch(marketItemsProvider((shopId: null, kind: null, search: null, featured: false))).value ??
            const <ShopItem>[];
    final items = [...featured, ...popular.where((p) => !featured.any((f) => f.id == p.id))].take(8).toList();
    if (shops.isEmpty && items.isEmpty) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;
    // Two side by side on a phone, like the Shop tab.
    final width = ((MediaQuery.sizeOf(context).width - Space.gutter * 2 - Space.md) / 2).clamp(150.0, 220.0);

    Widget row({required double height, required int count, required IndexedWidgetBuilder card}) => SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: EdgeInsets.zero,
            itemCount: count,
            separatorBuilder: (_, _) => const SizedBox(width: Space.md),
            itemBuilder: card,
          ),
        );

    return FadeSlideIn(
      delay: MotionTokens.stagger * 9,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: Space.xl),
          Row(
            children: [
              Expanded(child: Text(shops.isEmpty ? 'Popular right now' : 'Shops on your street', style: text.titleLarge)),
              TextButton(onPressed: onOpenMarket, child: const Text('See all')),
            ],
          ),
          const SizedBox(height: Space.sm),
          if (shops.isNotEmpty)
            row(
              height: StorefrontCard.heightFor(context),
              count: shops.length.clamp(0, 6),
              card: (_, i) => StorefrontCard(
                key: ValueKey(shops[i].id),
                shop: shops[i],
                width: width,
                delay: MotionTokens.stagger * (9 + i.clamp(0, 3)),
                onOpen: onOpenShop,
              ),
            ),
          if (items.isNotEmpty) ...[
            if (shops.isNotEmpty) ...[
              const SizedBox(height: Space.xl),
              Text('Popular right now', style: text.titleLarge),
              const SizedBox(height: Space.md),
            ],
            if (items.length == 1)
              MenuRow(item: items.first, onOpen: onOpenItem, showShop: true)
            else
              row(
                height: width + ItemCard.textHeight(context),
                count: items.length,
                card: (_, i) => SizedBox(
                  key: ValueKey(items[i].id),
                  width: width,
                  child: ItemCard(item: items[i], onOpen: onOpenItem),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
