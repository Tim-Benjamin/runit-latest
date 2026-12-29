import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'market_cards.dart';
import 'market_widgets.dart';
import 'storefront.dart';

/// Inside one shop: its front, the facts, and everything it sells as a list.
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
    // The list is usually here already: use it, so the shop is drawn from the
    // first frame while the page opens out of its card.
    final shop = shopAsync.value ??
        ref
            .watch(marketShopsProvider((kind: null, search: null)))
            .value
            ?.where((s) => s.id == widget.shopId)
            .firstOrNull;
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
    final paper = theme.brightness == Brightness.dark ? scheme.surface : RunitColors.paper;
    final items = ref.watch(marketItemsProvider((shopId: shop.id, kind: null, search: null, featured: false)));
    final e = watchShopEngagement(ref, shop);
    final safe = MediaQuery.paddingOf(context);
    final awning = safe.top + 34;
    final front = awning + 160;
    final quiet = text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final about = (shop.description ?? '').trim();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkStatusIcons,
      child: Scaffold(
        backgroundColor: paper,
        body: Stack(
          children: [
            RefreshIndicator(
              edgeOffset: awning,
              onRefresh: () async {
                ref.invalidate(marketShopsProvider);
                ref.invalidate(marketItemsProvider);
              },
              child: CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  // ── Shop front: window under the awning ──
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: front,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(top: awning - 26),
                            child: ShopWindow(shop: shop, photo: NetPhoto.new, iconSize: 84),
                          ),
                          Align(
                            alignment: Alignment.topCenter,
                            child: Awning(
                              color: shopColor(shop.id),
                              height: awning,
                              delay: const Duration(milliseconds: 160),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── Who they are ──
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
                    sliver: SliverList.list(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: Text(shop.name, style: text.headlineLarge)),
                            const SizedBox(width: Space.sm),
                            LikeHeart(
                              liked: e.liked,
                              count: e.likes,
                              size: 26,
                              onTap: () => ref.read(engagementProvider.notifier).toggleLike('shop', shop.id, e),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.xs),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: shop.isOpen ? 'Open' : 'Closed',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: shop.isOpen ? context.statusColors.live : context.statusColors.cancelled,
                                ),
                              ),
                              if ((shop.hours ?? '').isNotEmpty) TextSpan(text: ' · ${shop.hours}'),
                            ],
                          ),
                          style: quiet,
                        ),
                        Text(
                          [
                            if ((shop.locationLabel ?? '').isNotEmpty) shop.locationLabel!,
                            '${compactCount(e.views)} views',
                          ].join(' · '),
                          style: quiet,
                        ),
                        if ((shop.tagline ?? '').isNotEmpty) ...[
                          const SizedBox(height: Space.md),
                          Text(shop.tagline!, style: text.titleMedium),
                        ],
                        if (about.isNotEmpty) ...[
                          const SizedBox(height: Space.xs),
                          Text(about, style: text.bodyMedium?.copyWith(height: 1.5)),
                        ],
                        const SizedBox(height: Space.lg),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            shop.isOpen
                                ? 'A runner picks it up and brings it to you. Pay cash on delivery.'
                                : 'This shop is closed right now. You can still look around.',
                            style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(height: Space.xl),
                        Text('What they sell', style: text.headlineSmall),
                      ],
                    ),
                  ),

                  // ── What they sell ──
                  ...items.when<List<Widget>>(
                    loading: () => [
                      const SliverToBoxAdapter(
                        child: Padding(padding: EdgeInsets.all(Space.xxl), child: Center(child: LiveDot(size: 14))),
                      ),
                    ],
                    error: (err, _) => [
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 300,
                          child: RunitErrorView(error: err, onRetry: () => ref.invalidate(marketItemsProvider)),
                        ),
                      ),
                    ],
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
                          sliver: SliverList.builder(
                            itemCount: list.length,
                            itemBuilder: (_, i) {
                              final row = MenuRow(item: list[i], onOpen: widget.onOpenItem);
                              return i < 5
                                  ? FadeSlideIn(
                                      key: ValueKey(list[i].id),
                                      delay: Duration(milliseconds: 60 * (i + 2)),
                                      duration: const Duration(milliseconds: 420),
                                      offset: const Offset(0, 26),
                                      child: row,
                                    )
                                  : KeyedSubtree(key: ValueKey(list[i].id), child: row);
                            },
                          ),
                        ),
                    ],
                  ),
                  SliverToBoxAdapter(child: SizedBox(height: safe.bottom + 110)),
                ],
              ),
            ),

            // ── Back button; becomes a bar with the shop's name as you scroll ──
            ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (_, off, _) {
                final t = ((off - front + awning + 40) / 50).clamp(0.0, 1.0);
                final drop = (46 - off).clamp(0.0, 46.0);
                return Container(
                  height: safe.top + 58 + drop,
                  padding: EdgeInsets.fromLTRB(Space.lg, safe.top + 6 + drop, Space.lg, 6),
                  color: paper.withValues(alpha: t),
                  child: Row(
                    children: [
                      BouncyIconButton(
                        icon: Icons.arrow_back_rounded,
                        onPressed: widget.onClose,
                        tooltip: 'Back',
                        color: RunitColors.ink,
                        background: Colors.white,
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Opacity(
                          opacity: t,
                          child: Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            Positioned(left: 0, right: 0, bottom: safe.bottom + Space.lg, child: CartBar(onOpen: widget.onOpenCart)),
          ],
        ),
      ),
    );
  }
}
