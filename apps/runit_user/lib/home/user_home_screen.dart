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
  });

  final Profile profile;
  final ValueChanged<OrderCategory> onNewOrder;
  final OpenOrder onOpenOrder;
  final VoidCallback onOpenAccount;
  final VoidCallback onOpenMarket;
  final OpenItem onOpenItem;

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
            FadeSlideIn(delay: step * 5, child: _GetAnything(onNewOrder: onNewOrder)),

            // ── Marketplace teaser ──
            _PopularNow(onOpenMarket: onOpenMarket, onOpenItem: onOpenItem),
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

/// Food first and biggest, then the rest. The cards are plain on purpose, so
/// the drawings carry all the colour.
class _GetAnything extends StatelessWidget {
  const _GetAnything({required this.onNewOrder});

  final ValueChanged<OrderCategory> onNewOrder;

  @override
  Widget build(BuildContext context) {
    // Room for the words at the current text size, plus the drawing.
    final words = 58 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final small = words + 84;
    Widget tile(int i, OrderCategory c, double height) => SizedBox(
          height: height,
          width: double.infinity,
          child: _CategoryTile(category: c, index: i, onTap: () => onNewOrder(c)),
        );

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: tile(0, OrderCategory.food, small * 2 + Space.md)),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                children: [
                  tile(1, OrderCategory.groceries, small),
                  const SizedBox(height: Space.md),
                  tile(2, OrderCategory.gas, small),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        tile(3, OrderCategory.parcel, words + 50),
      ],
    );
  }
}

/// A card with its corner cut away for a round arrow button.
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.index, required this.onTap});

  final OrderCategory category;
  final int index;
  final VoidCallback onTap;

  static const _cut = 46.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final big = category == OrderCategory.food;
    // The drawings land one after another, with a little bounce.
    final wait = 0.25 + index * 0.1;
    void open() {
      HapticFeedback.selectionClick();
      onTap();
    }

    final drawing = TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.of(context).decorativeDuration(const Duration(milliseconds: 1100)),
      curve: Interval(wait, wait + 0.44, curve: Curves.easeOutBack),
      builder: (_, t, child) => Transform.scale(scale: t, alignment: Alignment.bottomCenter, child: child),
      // Flies into the order form's header.
      child: Hero(
        tag: 'category-${category.name}',
        child: CategoryArt(
          category: category,
          size: switch (category) {
            OrderCategory.food => 140,
            OrderCategory.parcel => 92,
            _ => 76,
          },
        ),
      ),
    );

    return PressableScale(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Material(
            color: scheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: CutCornerBorder(cut: _cut, side: BorderSide(color: scheme.outlineVariant)),
            child: InkWell(
              onTap: open,
              child: Stack(
                children: [
                  switch (category) {
                    OrderCategory.food =>
                      Positioned(left: 0, right: 0, bottom: _cut - 8, child: Center(heightFactor: 1, child: drawing)),
                    OrderCategory.parcel => Positioned(right: _cut + 14, bottom: 6, child: drawing),
                    _ => Positioned(left: 12, bottom: 5, child: drawing),
                  },
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          category.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: big ? text.headlineSmall : text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        // The small cards have room for one line: shrink a
                        // little rather than cut it off.
                        _oneLine(
                          !big,
                          Text(
                            category.tagline,
                            maxLines: big ? 2 : 1,
                            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: ExcludeSemantics(
              child: Material(
                color: big ? scheme.primary : scheme.surfaceContainerLow,
                shape: const CircleBorder(),
                elevation: big ? 0 : 1.5,
                shadowColor: const Color(0x55000000),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: open,
                  child: SizedBox.square(
                    dimension: _cut - 8,
                    child: Icon(
                      Icons.north_east_rounded,
                      size: 18,
                      color: big ? scheme.onPrimary : scheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _oneLine(bool shrink, Widget line) =>
      shrink ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: line) : line;
}

/// A few top picks from the shops; "See all" opens the Shop tab.
/// Same cards as there, so an item can be added right from Home.
class _PopularNow extends ConsumerWidget {
  const _PopularNow({required this.onOpenMarket, required this.onOpenItem});

  final VoidCallback onOpenMarket;
  final OpenItem onOpenItem;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final featured =
        ref.watch(marketItemsProvider((shopId: null, kind: null, search: null, featured: true))).value ?? const <ShopItem>[];
    final popular = featured.length >= 3
        ? const <ShopItem>[]
        : ref.watch(marketItemsProvider((shopId: null, kind: null, search: null, featured: false))).value ??
            const <ShopItem>[];
    final items = [...featured, ...popular.where((p) => !featured.any((f) => f.id == p.id))].take(8).toList();
    if (items.isEmpty) return const SizedBox.shrink();

    // Two side by side on a phone, like the Shop tab.
    final width = ((MediaQuery.sizeOf(context).width - Space.gutter * 2 - Space.md) / 2).clamp(150.0, 220.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: Space.xl),
        Row(
          children: [
            Expanded(child: Text('Popular right now', style: Theme.of(context).textTheme.titleLarge)),
            TextButton(onPressed: onOpenMarket, child: const Text('See all')),
          ],
        ),
        const SizedBox(height: Space.sm),
        if (items.length == 1)
          _rise(0, MenuRow(item: items.first, onOpen: onOpenItem, showShop: true))
        else
          SizedBox(
            height: width + ItemCard.textHeight(context),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: EdgeInsets.zero,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.md),
              itemBuilder: (_, i) => SizedBox(
                key: ValueKey(items[i].id),
                width: width,
                child: _rise(i, ItemCard(item: items[i], onOpen: onOpenItem)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _rise(int i, Widget card) => FadeSlideIn(
        delay: Duration(milliseconds: 60 * i.clamp(0, 5)),
        duration: const Duration(milliseconds: 420),
        offset: const Offset(0, 26),
        child: card,
      );
}
