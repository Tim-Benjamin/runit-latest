import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'market_cards.dart';
import 'market_widgets.dart';

/// One shop: parallax cover, details, likes, and everything it sells.
class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({
    super.key,
    required this.shopId,
    required this.onClose,
    required this.onOpenItem,
    required this.onOpenCart,
  });

  final String shopId;
  final VoidCallback onClose;
  final OpenItem onOpenItem;
  final VoidCallback onOpenCart;

  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends ConsumerState<ShopScreen> {
  final _scroll = ScrollController();
  final _offset = ValueNotifier<double>(0);
  bool _viewed = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _offset.value = _scroll.offset);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shopAsync = ref.watch(marketShopProvider(widget.shopId));
    final shop = shopAsync.value;
    if (shop == null) {
      return Scaffold(
        appBar: AppBar(leading: BackButton(onPressed: widget.onClose)),
        body: shopAsync.isLoading
            ? const RunitLoadingView()
            : shopAsync.hasError
                ? RunitErrorView(error: shopAsync.error!, onRetry: () => ref.invalidate(marketShopsProvider))
                : const Center(child: Text('This shop isn’t available any more.')),
      );
    }
    if (!_viewed) {
      _viewed = true;
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (mounted) ref.read(engagementProvider.notifier).view('shop', shop.id, shop.engagement);
      });
    }

    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final motion = Motion.of(context);
    final items = ref.watch(marketItemsProvider((shopId: shop.id, kind: null, search: null, featured: false)));
    final e = watchShopEngagement(ref, shop);
    final top = MediaQuery.paddingOf(context).top;
    const coverH = 240.0;

    Future<void> like() => ref.read(engagementProvider.notifier).toggleLike('shop', shop.id, e);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Stack(
          children: [
            RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(marketShopsProvider);
                ref.invalidate(marketItemsProvider);
              },
              child: CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                slivers: [
                  // ── Cover with parallax + stretch ──
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: coverH,
                      child: ValueListenableBuilder<double>(
                        valueListenable: _offset,
                        builder: (_, off, child) {
                          final pull = off < 0 ? -off : 0.0;
                          final drift = motion.decorative && off > 0 ? off * 0.45 : 0.0;
                          return OverflowBox(
                            alignment: Alignment.bottomCenter,
                            maxHeight: coverH + pull,
                            child: Transform.translate(
                              offset: Offset(0, drift),
                              child: SizedBox(height: coverH + pull, width: double.infinity, child: child),
                            ),
                          );
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // Flies up from the shop card's cover.
                            Hero(tag: shopCoverTag(shop.id), child: ShopCover(shop: shop, emojiSize: 72)),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0x80000000), Color(0x00000000), Color(0x99000000)],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // ── Header card overlapping the cover ──
                  SliverToBoxAdapter(
                    child: _SheetRise(
                      child: Transform.translate(
                      offset: const Offset(0, -28),
                      child: Container(
                        decoration: BoxDecoration(
                          color: theme.scaffoldBackgroundColor,
                          borderRadius: const BorderRadius.vertical(top: Corners.xl),
                        ),
                        padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Transform.translate(
                                  offset: const Offset(0, -26),
                                  child: Hero(
                                    tag: shopLogoTag(shop.id),
                                    child: ShopLogo(name: shop.name, url: shop.logoUrl, size: 76),
                                  ),
                                ),
                                const Spacer(),
                                Padding(
                                  padding: const EdgeInsets.only(top: Space.md),
                                  child: LikeHeart(liked: e.liked, onTap: like, count: e.likes, size: 26),
                                ),
                              ],
                            ),
                            Transform.translate(
                              offset: const Offset(0, -14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FadeSlideIn(delay: MotionTokens.stagger, child: Text(shop.name, style: text.headlineMedium)),
                                  if (shop.tagline != null) ...[
                                    const SizedBox(height: 2),
                                    FadeSlideIn(
                                      delay: MotionTokens.stagger * 2,
                                      child: Text(shop.tagline!, style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
                                    ),
                                  ],
                                  const SizedBox(height: Space.md),
                                  FadeSlideIn(
                                    delay: MotionTokens.stagger * 3,
                                    child: Wrap(
                                      spacing: Space.sm,
                                      runSpacing: Space.sm,
                                      children: [
                                        _InfoPill(
                                          icon: shop.isOpen ? null : Icons.do_not_disturb_on_outlined,
                                          live: shop.isOpen,
                                          label: shop.isOpen ? 'Open now' : 'Closed now',
                                          tone: shop.isOpen ? RunitColors.mint : RunitColors.coral,
                                        ),
                                        if (shop.hours != null) _InfoPill(icon: Icons.schedule_rounded, label: shop.hours!),
                                        if (shop.locationLabel != null) _InfoPill(icon: Icons.place_outlined, label: shop.locationLabel!),
                                        _InfoPill(
                                          icon: Icons.visibility_outlined,
                                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                                            CountUp(value: e.views, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                            const Text(' views', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                          ]),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if ((shop.description ?? '').trim().isNotEmpty) ...[
                                    const SizedBox(height: Space.lg),
                                    FadeSlideIn(
                                      delay: MotionTokens.stagger * 4,
                                      child: Text(shop.description!.trim(), style: text.bodyMedium?.copyWith(height: 1.5)),
                                    ),
                                  ],
                                  if (!shop.isOpen) ...[
                                    const SizedBox(height: Space.lg),
                                    Container(
                                      padding: const EdgeInsets.all(Space.md),
                                      decoration: BoxDecoration(
                                        color: RunitColors.amber.withValues(alpha: 0.15),
                                        borderRadius: Corners.card,
                                      ),
                                      child: const Row(children: [
                                        Icon(Icons.info_outline_rounded, color: RunitColors.amber),
                                        SizedBox(width: Space.sm),
                                        Expanded(child: Text('This shop is closed right now. You can browse and come back when it opens.')),
                                      ]),
                                    ),
                                  ],
                                  const SizedBox(height: Space.lg),
                                  Text(
                                    items.value == null ? 'Menu' : 'Menu · ${items.value!.length}',
                                    style: text.titleLarge,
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

                  // ── Items ──
                  ...items.when<List<Widget>>(
                    loading: () => [const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(Space.xxl), child: Center(child: LiveDot(size: 14))))],
                    error: (err, _) => [SliverToBoxAdapter(child: SizedBox(height: 300, child: RunitErrorView(error: err, onRetry: () => ref.invalidate(marketItemsProvider))))],
                    data: (list) => [
                      if (list.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.all(Space.xxl),
                            child: Text('Nothing listed yet.', textAlign: TextAlign.center, style: text.bodyLarge),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                          sliver: ItemGrid(items: list, onOpen: widget.onOpenItem, showShop: false),
                        ),
                    ],
                  ),
                  SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 110)),
                ],
              ),
            ),

            // ── Top bar that fills in as you scroll ──
            ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (_, off, _) {
                final t = ((off - coverH + 120) / 60).clamp(0.0, 1.0);
                return Container(
                  height: top + 60,
                  padding: EdgeInsets.fromLTRB(Space.md, top + Space.sm, Space.md, Space.sm),
                  color: theme.scaffoldBackgroundColor.withValues(alpha: t),
                  child: Row(
                    children: [
                      BouncyIconButton(
                        icon: Icons.arrow_back_rounded,
                        onPressed: widget.onClose,
                        tooltip: 'Back',
                        color: Color.lerp(Colors.white, scheme.onSurface, t),
                        background: Color.lerp(const Color(0x66000000), scheme.surfaceContainerHigh, t),
                        size: 42,
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Opacity(
                          opacity: t,
                          child: Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium),
                        ),
                      ),
                      BouncyIconButton(
                        icon: Icons.shopping_bag_outlined,
                        onPressed: widget.onOpenCart,
                        tooltip: 'Cart',
                        color: Color.lerp(Colors.white, scheme.onSurface, t),
                        background: Color.lerp(const Color(0x66000000), scheme.surfaceContainerHigh, t),
                        size: 42,
                      ),
                    ],
                  ),
                );
              },
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.paddingOf(context).bottom + Space.md,
              child: CartBar(onOpen: widget.onOpenCart),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({this.icon, this.label, this.child, this.tone, this.live = false});

  final IconData? icon;
  final String? label;
  final Widget? child;
  final Color? tone;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = tone ?? scheme.onSurfaceVariant;
    return Container(
      padding: EdgeInsets.fromLTRB(live ? 2 : 10, 6, 12, 6),
      decoration: BoxDecoration(
        color: tone == null ? scheme.surfaceContainerHigh : tone!.withValues(alpha: 0.14),
        borderRadius: Corners.pill,
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: tone == null ? scheme.onSurface : fg),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (live) LiveDot(size: 7, color: fg) else if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)],
            child ?? Text(label ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

/// The white sheet under the cover rises into place as the page opens,
/// while the cover and logo fly in from the card.
class _SheetRise extends StatelessWidget {
  const _SheetRise({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)?.animation;
    if (route == null || !Motion.of(context).decorative) return child;
    final curved = CurvedAnimation(parent: route, curve: const Interval(0.15, 1, curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.18), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}
