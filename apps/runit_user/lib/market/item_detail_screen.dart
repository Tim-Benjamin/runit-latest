import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'cart.dart';
import 'market_cards.dart';
import 'market_widgets.dart';

/// What the item route receives: the card's item (so the page draws at once)
/// and where the "View more" button was (so the page grows out of it).
class ItemRouteArgs {
  const ItemRouteArgs({this.item, this.origin});

  final ShopItem? item;
  final MorphOrigin? origin;
}

class ItemDetailScreen extends ConsumerStatefulWidget {
  const ItemDetailScreen({
    super.key,
    required this.itemId,
    this.initial,
    required this.onClose,
    required this.onOpenShop,
    required this.onOpenCart,
  });

  final String itemId;
  final ShopItem? initial;
  final VoidCallback onClose;
  final ValueChanged<String> onOpenShop;
  final VoidCallback onOpenCart;

  @override
  ConsumerState<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends ConsumerState<ItemDetailScreen> {
  final _pc = PageController();
  final _note = TextEditingController();
  int _page = 0;
  int _qty = 1;
  bool _viewed = false;

  @override
  void dispose() {
    _pc.dispose();
    _note.dispose();
    super.dispose();
  }

  void _countView(ShopItem item) {
    if (_viewed) return;
    _viewed = true;
    // After the grow animation, so the count ticks up in view.
    Future<void>.delayed(const Duration(milliseconds: 650), () {
      if (mounted) ref.read(engagementProvider.notifier).view('item', item.id, item.engagement);
    });
  }

  void _goTo(int i) {
    HapticFeedback.selectionClick();
    _pc.animateToPage(i, duration: Motion.of(context).essential(MotionTokens.standard), curve: MotionTokens.standardCurve);
  }

  Future<void> _add(ShopItem item) async {
    final ok = await addToCart(context, ref, item, qty: _qty, note: _note.text);
    if (!ok) throw const ActionCancelled();
    HapticFeedback.mediumImpact().ignore();
    _note.clear();
    if (mounted) setState(() => _qty = 1);
  }

  @override
  Widget build(BuildContext context) {
    final fresh = ref.watch(marketItemProvider(widget.itemId));
    final item = fresh.value ?? widget.initial;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (item == null) {
      return Scaffold(
        appBar: AppBar(leading: BackButton(onPressed: widget.onClose)),
        body: fresh.isLoading
            ? const RunitLoadingView()
            : fresh.hasError
                ? RunitErrorView(error: fresh.error!, onRetry: () => ref.invalidate(marketItemProvider(widget.itemId)))
                : const Center(child: Text('This item isn’t available any more.')),
      );
    }
    _countView(item);

    final text = theme.textTheme;
    final e = watchItemEngagement(ref, item);
    const step = MotionTokens.stagger;
    final width = MediaQuery.sizeOf(context).width;
    final top = MediaQuery.paddingOf(context).top;
    final cart = ref.watch(cartProvider);
    final inCart = cart.qtyOf(item.id);

    Future<void> like() => ref.read(engagementProvider.notifier).toggleLike('item', item.id, e);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Stack(
          children: [
            CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                // ── Gallery ──
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: (width * 1.02).clamp(260.0, 560.0),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PhotoCarousel(
                          images: item.images,
                          controller: _pc,
                          dotsBottom: 18,
                          onPage: (i) => setState(() => _page = i),
                          onTap: (i) => PhotoViewer.open(context, item.images, i),
                          onDoubleTap: e.liked ? null : () => like().ignore(),
                        ),
                        const IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0, 0.25],
                                colors: [Color(0x66000000), Color(0x00000000)],
                              ),
                            ),
                          ),
                        ),
                        if (!item.canOrder)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 40,
                            child: Center(
                              child: Chip(
                                label: Text(item.inStock ? 'Shop is closed right now' : 'Out of stock'),
                                backgroundColor: const Color(0xDD000000),
                                labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                // ── Thumbnails ──
                if (item.images.length > 1)
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 76,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
                        itemCount: item.images.length,
                        separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
                        itemBuilder: (_, i) => GestureDetector(
                          onTap: () => _goTo(i),
                          child: AnimatedContainer(
                            duration: Motion.of(context).essential(MotionTokens.standard),
                            width: 64,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: i == _page ? scheme.primary : Colors.transparent, width: 2.5),
                            ),
                            padding: const EdgeInsets.all(2),
                            child: AnimatedOpacity(
                              opacity: i == _page ? 1 : 0.55,
                              duration: Motion.of(context).essential(MotionTokens.standard),
                              child: ClipRRect(borderRadius: BorderRadius.circular(10), child: NetPhoto(item.images[i])),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // ── Details ──
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, 0),
                  sliver: SliverList.list(children: [
                    FadeSlideIn(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _ShopChip(item: item, onTap: () => widget.onOpenShop(item.shopId)),
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    FadeSlideIn(delay: step, child: Text(item.name, style: text.headlineMedium)),
                    const SizedBox(height: Space.sm),
                    FadeSlideIn(delay: step * 2, child: PriceTag(item: item, big: true)),
                    const SizedBox(height: Space.lg),
                    FadeSlideIn(
                      delay: step * 3,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
                        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: Corners.card),
                        child: Row(
                          children: [
                            Icon(Icons.visibility_rounded, color: scheme.onSurfaceVariant),
                            const SizedBox(width: Space.sm),
                            CountUp(value: e.views, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                            const SizedBox(width: 4),
                            Text('views', style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                            const Spacer(),
                            LikeHeart(liked: e.liked, onTap: like, count: e.likes, size: 26),
                          ],
                        ),
                      ),
                    ),
                    if ((item.description ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: Space.xl),
                      FadeSlideIn(delay: step * 4, child: Text('About this', style: text.titleMedium)),
                      const SizedBox(height: Space.sm),
                      FadeSlideIn(
                        delay: step * 4,
                        child: _ExpandableText(item.description!.trim()),
                      ),
                    ],
                    const SizedBox(height: Space.xl),
                    FadeSlideIn(
                      delay: step * 5,
                      child: Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          const _Fact(icon: Icons.payments_outlined, label: 'Cash on delivery'),
                          const _Fact(icon: Icons.directions_walk_rounded, label: 'Runner picks it up'),
                          if (item.inStock)
                            const _Fact(icon: Icons.check_circle_outline_rounded, label: 'In stock', good: true),
                        ],
                      ),
                    ),
                    if (item.canOrder) ...[
                      const SizedBox(height: Space.xl),
                      FadeSlideIn(
                        delay: step * 6,
                        child: Row(
                          children: [
                            Expanded(child: Text('Quantity', style: text.titleMedium)),
                            QtyStepper(value: _qty, onChanged: (v) => setState(() => _qty = v)),
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      FadeSlideIn(
                        delay: step * 6,
                        child: RunitTextField(
                          controller: _note,
                          label: 'Note for the shop (optional)',
                          hintText: 'e.g. no pepper, size M, black',
                          icon: Icons.sticky_note_2_outlined,
                          textCapitalization: TextCapitalization.sentences,
                        ),
                      ),
                    ],
                    SizedBox(height: 140 + MediaQuery.paddingOf(context).bottom + (cart.isEmpty ? 0 : 64)),
                  ]),
                ),
              ],
            ),

            // ── Floating top buttons ──
            Positioned(
              top: top + Space.sm,
              left: Space.md,
              right: Space.md,
              child: Row(
                children: [
                  _GlassButton(icon: Icons.arrow_back_rounded, onTap: widget.onClose, tooltip: 'Back'),
                  const Spacer(),
                  _GlassButton(
                    icon: e.liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: e.liked ? heartPink : null,
                    onTap: () => like().ignore(),
                    tooltip: 'Like',
                  ),
                  const SizedBox(width: Space.sm),
                  _GlassButton(icon: Icons.shopping_bag_outlined, onTap: widget.onOpenCart, tooltip: 'Cart', badge: cart.count),
                ],
              ),
            ),

            // ── Bottom: cart bar + add button ──
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CartBar(onOpen: widget.onOpenCart, bottom: Space.sm),
                  Container(
                    padding: EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, MediaQuery.paddingOf(context).bottom + Space.md),
                    decoration: BoxDecoration(
                      color: theme.scaffoldBackgroundColor,
                      boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 20, offset: Offset(0, -4))],
                    ),
                    child: RunitButton(
                      key: ValueKey('add-${item.canOrder}'),
                      label: !item.canOrder
                          ? (item.inStock ? 'Shop is closed' : 'Out of stock')
                          : inCart > 0
                              ? 'Add $_qty more · ${ghs(item.price * _qty)}'
                              : 'Add to cart · ${ghs(item.price * _qty)}',
                      icon: const Icon(Icons.add_shopping_cart_rounded),
                      onPressed: item.canOrder ? () => _add(item) : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShopChip extends StatelessWidget {
  const _ShopChip({required this.item, required this.onTap});

  final ShopItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PressableScale(
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: Corners.pill,
        child: InkWell(
          borderRadius: Corners.pill,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ShopLogo(name: item.shopName, url: item.shopLogoUrl, size: 28),
                const SizedBox(width: Space.sm),
                Flexible(child: Text(item.shopName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded, size: 18, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.label, this.good = false});

  final IconData icon;
  final String label;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = good ? const Color(0xFF00806A) : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: good ? RunitColors.mint.withValues(alpha: 0.14) : scheme.surfaceContainerHigh,
        borderRadius: Corners.pill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: fg, fontSize: 13)),
        ],
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({required this.icon, required this.onTap, this.tooltip, this.color, this.badge = 0});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final Color? color;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        BouncyIconButton(
          icon: icon,
          onPressed: onTap,
          tooltip: tooltip,
          color: color ?? Colors.white,
          background: const Color(0x66000000),
        ),
        if (badge > 0)
          Positioned(
            right: -2,
            top: -2,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(badge),
              tween: Tween(begin: 0.4, end: 1),
              duration: Motion.of(context).essential(const Duration(milliseconds: 600)),
              curve: Curves.elasticOut,
              builder: (_, s, child) => Transform.scale(scale: s, child: child),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: const BoxDecoration(color: RunitColors.mint, borderRadius: Corners.pill),
                child: Text('$badge', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: RunitColors.cyprusInk)),
              ),
            ),
          ),
      ],
    );
  }
}

class _ExpandableText extends StatefulWidget {
  const _ExpandableText(this.text);

  final String text;

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5);
    final long = widget.text.length > 220;
    return GestureDetector(
      onTap: long ? () => setState(() => _open = !_open) : null,
      child: AnimatedSize(
        duration: Motion.of(context).essential(MotionTokens.standard),
        curve: MotionTokens.standardCurve,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.text, style: style, maxLines: _open || !long ? null : 4, overflow: _open || !long ? null : TextOverflow.fade),
            if (long)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_open ? 'Show less' : 'Read more',
                    style: TextStyle(fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.primary)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen photos: pinch to zoom, swipe between them, drag down to close.
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({super.key, required this.images, required this.initial});

  final List<String> images;
  final int initial;

  static Future<void> open(BuildContext context, List<String> images, int index) {
    if (images.isEmpty) return Future.value();
    final d = Motion.of(context).essential(const Duration(milliseconds: 320));
    return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: d,
      reverseTransitionDuration: d,
      pageBuilder: (_, _, _) => PhotoViewer(images: images, initial: index),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
      ),
    ));
  }

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final _pc = PageController(initialPage: widget.initial);
  late final _page = ValueNotifier<double>(widget.initial.toDouble());
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    _pc.addListener(() => _page.value = _pc.page ?? 0);
  }

  @override
  void dispose() {
    _pc.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = (1 - _drag.abs() / 400).clamp(0.3, 1.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: Colors.black.withValues(alpha: 0.96 * fade),
        child: Stack(
          children: [
            GestureDetector(
              onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
              onVerticalDragEnd: (d) {
                if (_drag.abs() > 120 || d.velocity.pixelsPerSecond.dy.abs() > 900) {
                  Navigator.pop(context);
                } else {
                  setState(() => _drag = 0);
                }
              },
              child: Transform.translate(
                offset: Offset(0, _drag),
                child: PageView.builder(
                  controller: _pc,
                  itemCount: widget.images.length,
                  itemBuilder: (_, i) => InteractiveViewer(
                    minScale: 1,
                    maxScale: 5,
                    child: Center(child: NetPhoto(widget.images[i], fit: BoxFit.contain)),
                  ),
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + Space.sm,
              right: Space.md,
              child: _GlassButton(icon: Icons.close_rounded, onTap: () => Navigator.pop(context), tooltip: 'Close'),
            ),
            if (widget.images.length > 1)
              Positioned(
                left: 0,
                right: 0,
                bottom: MediaQuery.paddingOf(context).bottom + Space.xl,
                child: PageDots(count: widget.images.length, page: _page),
              ),
          ],
        ),
      ),
    );
  }
}
