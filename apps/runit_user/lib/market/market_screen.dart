import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'cart.dart';
import 'market_cards.dart';
import 'market_widgets.dart';

/// The Shop tab: search, kinds, featured picks, shops and items.
class MarketScreen extends ConsumerStatefulWidget {
  const MarketScreen({super.key, required this.onOpenItem, required this.onOpenShop, required this.onOpenCart});

  final OpenItem onOpenItem;
  final OpenShop onOpenShop;
  final VoidCallback onOpenCart;

  @override
  ConsumerState<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends ConsumerState<MarketScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String? _query;
  ShopKind? _kind;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final q = v.trim();
      if (mounted) setState(() => _query = q.isEmpty ? null : q);
    });
  }

  ItemsQuery get _itemsQuery => (shopId: null, kind: _kind?.name, search: _query, featured: false);
  MarketQuery get _shopsQuery => (kind: _kind?.name, search: _query);

  Future<void> _refresh() async {
    ref.invalidate(marketShopsProvider);
    ref.invalidate(marketItemsProvider);
    await ref.read(marketItemsProvider(_itemsQuery).future).catchError((_) => <ShopItem>[]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final browsing = _query == null && _kind == null;
    final shops = ref.watch(marketShopsProvider(_shopsQuery));
    final items = ref.watch(marketItemsProvider(_itemsQuery));
    final featured = browsing ? ref.watch(marketItemsProvider((shopId: null, kind: null, search: null, featured: true))) : null;
    final cartCount = ref.watch(cartProvider.select((c) => c.count));
    final bottom = MediaQuery.paddingOf(context).bottom;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final revealKey = '${_kind?.name}/$_query';

    return Scaffold(
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _refresh,
            edgeOffset: MediaQuery.paddingOf(context).top + 64,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              slivers: [
                // Big title that shrinks into the bar; search and kinds stay
                // pinned under it, clear of the status bar.
                SliverAppBar.large(
                  pinned: true,
                  automaticallyImplyLeading: false,
                  backgroundColor: theme.scaffoldBackgroundColor,
                  surfaceTintColor: Colors.transparent,
                  scrolledUnderElevation: 0,
                  title: const Text('Marketplace'),
                  actions: [
                    _CartButton(count: cartCount, onTap: widget.onOpenCart),
                    const SizedBox(width: Space.md),
                  ],
                  bottom: PreferredSize(
                    preferredSize: Size.fromHeight(52 * scale + 10 + 42 + 14),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                          child: _SearchField(controller: _search, onChanged: _onSearch, onClear: () {
                            _search.clear();
                            _onSearch('');
                          }),
                        ),
                        const SizedBox(height: 10),
                        _KindChips(
                          value: _kind,
                          onChanged: (k) {
                            HapticFeedback.selectionClick();
                            setState(() => _kind = k);
                          },
                        ),
                        const SizedBox(height: 14),
                      ],
                    ),
                  ),
                ),

                // ── Featured picks ──
                if (featured?.value case final picks? when picks.isNotEmpty) ...[
                  _sectionTitle(context, 'Top picks', Icons.local_fire_department_rounded),
                  SliverToBoxAdapter(
                    child: PopIn(child: _FeaturedCarousel(items: picks, onOpen: widget.onOpenItem)),
                  ),
                ],

                // ── Shops ──
                if (shops.value case final list? when list.isNotEmpty) ...[
                  _sectionTitle(context, browsing ? 'Shops' : 'Shops · ${list.length}', Icons.storefront_rounded),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: ShopCard.heightFor(context) + 22,
                      child: ListView.separated(
                        key: PageStorageKey('shops/$revealKey'),
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(Space.gutter, 4, Space.gutter, 18),
                        clipBehavior: Clip.none,
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const SizedBox(width: Space.md),
                        itemBuilder: (_, i) => PopIn(
                          key: ValueKey('$revealKey/${list[i].id}'),
                          delay: MotionTokens.stagger * i.clamp(0, 5),
                          from: const Offset(48, 0),
                          child: ShopCard(shop: list[i], onOpen: widget.onOpenShop),
                        ),
                      ),
                    ),
                  ),
                ],

                // ── Items ──
                _sectionTitle(
                  context,
                  browsing ? 'Popular right now' : (_query != null ? 'Results for “$_query”' : '${_kind!.emoji}  ${_kind!.label}'),
                  browsing ? Icons.trending_up_rounded : Icons.grid_view_rounded,
                ),
                ...items.when<List<Widget>>(
                  skipLoadingOnReload: true,
                  loading: () => [const SliverToBoxAdapter(child: _GridSkeleton())],
                  error: (e, _) => [
                    SliverToBoxAdapter(
                      child: SizedBox(height: 320, child: RunitErrorView(error: e, onRetry: _refresh)),
                    ),
                  ],
                  data: (list) => list.isEmpty
                      ? [SliverToBoxAdapter(child: PopIn(child: _EmptyMarket(searching: !browsing)))]
                      : [
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                            sliver: ItemGrid(items: list, onOpen: widget.onOpenItem, revealKey: revealKey),
                          ),
                        ],
                ),
                SliverToBoxAdapter(child: SizedBox(height: RunitNavScaffold.bottomSpace(context) + 72)),
              ],
            ),
          ),
          Positioned(left: 0, right: 0, bottom: bottom + Space.sm, child: CartBar(onOpen: widget.onOpenCart)),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title, IconData icon) {
    final text = Theme.of(context).textTheme;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, Space.md),
      sliver: SliverToBoxAdapter(
        child: AnimatedSwitcher(
          duration: Motion.of(context).essential(MotionTokens.standard),
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, if (current != null) current]),
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(a), child: child),
          ),
          child: Row(
            key: ValueKey(title),
            children: [
              Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: Space.sm),
              Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleLarge)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartButton extends StatelessWidget {
  const _CartButton({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        BouncyIconButton(icon: Icons.shopping_bag_outlined, onPressed: onTap, tooltip: 'Cart'),
        if (count > 0)
          Positioned(
            right: -2,
            top: -2,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(count),
              tween: Tween(begin: 0.4, end: 1),
              duration: Motion.of(context).essential(const Duration(milliseconds: 600)),
              curve: Curves.elasticOut,
              builder: (_, s, child) => Transform.scale(scale: s, child: child),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                constraints: const BoxConstraints(minWidth: 20),
                decoration: BoxDecoration(color: RunitColors.mint, borderRadius: Corners.pill, border: Border.all(color: Colors.white, width: 2)),
                child: Text('$count',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: RunitColors.cyprusInk)),
              ),
            ),
          ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged, required this.onClear});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, v, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search jollof, printing, earbuds…',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: v.text.isEmpty ? null : IconButton(onPressed: onClear, icon: const Icon(Icons.close_rounded)),
          filled: true,
          fillColor: scheme.surfaceContainerHigh,
          border: const OutlineInputBorder(borderRadius: Corners.pill, borderSide: BorderSide.none),
          enabledBorder: const OutlineInputBorder(borderRadius: Corners.pill, borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: Corners.pill, borderSide: BorderSide(color: scheme.primary, width: 2)),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }
}

class _KindChips extends StatelessWidget {
  const _KindChips({required this.value, required this.onChanged});

  final ShopKind? value;
  final ValueChanged<ShopKind?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = Motion.of(context);
    Widget chip(ShopKind? k) {
      final on = value == k;
      return PressableScale(
        child: GestureDetector(
          onTap: () => onChanged(on && k != null ? null : k),
          child: AnimatedContainer(
            duration: motion.essential(MotionTokens.standard),
            curve: MotionTokens.standardCurve,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: on ? RunitColors.cyprus : scheme.surfaceContainerHigh,
              borderRadius: Corners.pill,
            ),
            child: Text(
              k == null ? 'All' : '${k.emoji}  ${k.label}',
              style: TextStyle(fontWeight: FontWeight.w700, color: on ? RunitColors.sand : scheme.onSurface),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        children: [
          for (final k in [null, ...ShopKind.values]) ...[chip(k), const SizedBox(width: Space.sm)],
        ],
      ),
    );
  }
}

/// Big swipeable cards; the centred one is full size, its neighbours shrink
/// and tilt away slightly. Auto-advances until you swipe.
class _FeaturedCarousel extends StatefulWidget {
  const _FeaturedCarousel({required this.items, required this.onOpen});

  final List<ShopItem> items;
  final OpenItem onOpen;

  @override
  State<_FeaturedCarousel> createState() => _FeaturedCarouselState();
}

class _FeaturedCarouselState extends State<_FeaturedCarousel> {
  final _pc = PageController(viewportFraction: 0.86);
  Timer? _auto;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _auto?.cancel();
    if (Motion.of(context).decorative && widget.items.length > 1) {
      _auto = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!_pc.hasClients) return;
        final next = ((_pc.page ?? 0).round() + 1) % widget.items.length;
        _pc.animateToPage(next, duration: const Duration(milliseconds: 700), curve: MotionTokens.emphasizedCurve);
      });
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final tilt = Motion.of(context).decorative;
    return SizedBox(
      height: 190 + 64 * scale,
      child: NotificationListener<ScrollStartNotification>(
        // Stop auto-advancing once the person swipes.
        onNotification: (n) {
          if (n.dragDetails != null) _auto?.cancel();
          return false;
        },
        child: PageView.builder(
          controller: _pc,
          itemCount: widget.items.length,
          itemBuilder: (context, i) => AnimatedBuilder(
            animation: _pc,
            builder: (_, child) {
              var d = 0.0;
              if (_pc.hasClients && _pc.position.haveDimensions) d = ((_pc.page ?? 0) - i).clamp(-1.0, 1.0);
              final a = d.abs();
              return Transform(
                alignment: d > 0 ? Alignment.centerRight : Alignment.centerLeft,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateY(tilt ? d * 0.18 : 0),
                child: Transform.scale(scale: 1 - a * 0.08, child: Opacity(opacity: 1 - a * 0.3, child: child)),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _FeaturedCard(item: widget.items[i], onOpen: widget.onOpen),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeaturedCard extends ConsumerWidget {
  const _FeaturedCard({required this.item, required this.onOpen});

  final ShopItem item;
  final OpenItem onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final e = watchItemEngagement(ref, item);
    Future<void> like() => ref.read(engagementProvider.notifier).toggleLike('item', item.id, e);

    return ClipRRect(
      borderRadius: Corners.card,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PhotoCarousel(
            images: item.images,
            dotsTop: 16,
            onTap: (_) => onOpen(item, null),
            onDoubleTap: e.liked ? null : () => like().ignore(),
          ),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.22, 0.5, 1],
                  colors: [Color(0x59000000), Color(0x00000000), Color(0x00000000), Color(0xE600211E)],
                ),
              ),
            ),
          ),
          // Counts in a glass pill, top left; heart top right.
          Positioned(
            top: 10,
            left: 10,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: const BoxDecoration(color: Color(0x66000000), borderRadius: Corners.pill),
                child: EngagementRow(views: e.views, likes: e.likes, liked: e.liked, dark: true, size: 11),
              ),
            ),
          ),
          Positioned(top: 2, right: 2, child: LikeHeart(liked: e.liked, onPhoto: true, onTap: like)),
          Positioned(
            left: Space.lg,
            right: Space.md,
            bottom: Space.md,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                IgnorePointer(
                  child: Row(
                    children: [
                      ShopLogo(name: item.shopName, url: item.shopLogoUrl, size: 18),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(item.shopName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelMedium?.copyWith(color: Colors.white70, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                IgnorePointer(
                  child: Text(item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: Space.sm),
                Row(
                  children: [
                    Expanded(
                      child: IgnorePointer(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          children: [
                            Text(ghs(item.price),
                                style: text.titleMedium?.copyWith(color: RunitColors.mint, fontWeight: FontWeight.w900)),
                            if (item.compareAtPrice != null)
                              Text(ghs(item.compareAtPrice),
                                  style: text.labelMedium?.copyWith(color: Colors.white60, decoration: TextDecoration.lineThrough)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    ViewMoreButton(onOpen: (o) => onOpen(item, o), compact: true),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Row(
        children: [
          for (var i = 0; i < 2; i++) ...[
            if (i > 0) const SizedBox(width: Space.md),
            Expanded(
              child: Container(
                height: 300,
                decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: Corners.card),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyMarket extends StatelessWidget {
  const _EmptyMarket({required this.searching});

  final bool searching;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xl, Space.xxl, Space.xl),
      child: Column(
        children: [
          Icon(searching ? Icons.search_off_rounded : Icons.storefront_outlined, size: 56, color: scheme.onSurfaceVariant),
          const SizedBox(height: Space.md),
          Text(searching ? 'Nothing matches that' : 'Shops are setting up', style: text.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: Space.xs),
          Text(
            searching
                ? 'Try another word, or send a runner for it from Home.'
                : 'Check back soon. You can still send a runner for anything from Home.',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
