import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'cart_fly.dart';
import 'market_cards.dart';
import 'market_widgets.dart';

/// What the item route receives: the card's item (so the page draws at once)
/// and where its photo was (so the page grows out of it).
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
  });

  final String itemId;
  final ShopItem? initial;
  final VoidCallback onClose;
  final ValueChanged<String> onOpenShop;

  @override
  ConsumerState<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends ConsumerState<ItemDetailScreen> {
  final _note = TextEditingController();
  final _photo = GlobalKey();
  int _qty = 1;
  bool _viewed = false;
  bool _leaving = false;

  @override
  void dispose() {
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

  /// Adds it, sends the photo to the cart and goes back to the shop.
  Future<void> _add(ShopItem item) async {
    if (_leaving) return;
    final ok = await addToCart(context, ref, item, qty: _qty, note: _note.text);
    if (!ok || !mounted) return;
    _leaving = true;
    HapticFeedback.mediumImpact().ignore();
    final box = _photo.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      flyToCart(context, from: box.localToGlobal(Offset.zero) & box.size, photo: item.images.firstOrNull);
    }
    await Future<void>.delayed(Motion.of(context).decorativeDuration(const Duration(milliseconds: 260)));
    if (mounted) widget.onClose();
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
    final paper = theme.brightness == Brightness.dark ? RunitColors.cyprusDeep : RunitColors.paper;
    final e = watchItemEngagement(ref, item);
    final safe = MediaQuery.paddingOf(context);
    final photoH = (MediaQuery.sizeOf(context).height * 0.46).clamp(240.0, 520.0);
    final about = (item.description ?? '').trim();

    Future<void> like() => ref.read(engagementProvider.notifier).toggleLike('item', item.id, e);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightStatusIcons,
      child: Scaffold(
        backgroundColor: paper,
        body: Stack(
          children: [
            SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Photos ──
                  SizedBox(
                    key: _photo,
                    height: photoH,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PhotoCarousel(
                          images: item.images,
                          dotsBottom: 44,
                          onTap: (i) => PhotoViewer.open(context, item.images, i),
                          onDoubleTap: e.liked ? null : () => like().ignore(),
                        ),
                        const IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0, 0.28],
                                colors: [Color(0x59000000), Color(0x00000000)],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── The sheet slides up over the photo ──
                  Transform.translate(
                    offset: const Offset(0, -28),
                    child: FadeSlideIn(
                      delay: const Duration(milliseconds: 160),
                      duration: MotionTokens.emphasized,
                      offset: const Offset(0, 60),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(Space.gutter, 26, Space.gutter, 0),
                        decoration: BoxDecoration(
                          color: paper,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.name, style: text.headlineMedium),
                            const SizedBox(height: Space.sm),
                            PriceTag(item: item, big: true),
                            if (about.isNotEmpty) ...[
                              const SizedBox(height: Space.md),
                              _ExpandableText(about),
                            ],
                            const SizedBox(height: Space.lg),
                            Row(
                              children: [
                                Flexible(child: _ShopChip(item: item, onTap: () => widget.onOpenShop(item.shopId))),
                                const SizedBox(width: Space.md),
                                Text(
                                  '${compactCount(e.views)} views',
                                  style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                                const Spacer(),
                                LikeHeart(liked: e.liked, onTap: like, count: e.likes, size: 26),
                              ],
                            ),
                            if (item.canOrder) ...[
                              const SizedBox(height: Space.xl),
                              RunitTextField(
                                controller: _note,
                                label: 'Note for the shop (optional)',
                                hintText: 'e.g. no pepper, size M, black',
                                icon: Icons.sticky_note_2_outlined,
                                textCapitalization: TextCapitalization.sentences,
                              ),
                            ],
                            SizedBox(height: safe.bottom + 110),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: safe.top + Space.sm,
              left: Space.lg,
              child: _GlassButton(icon: Icons.close_rounded, onTap: widget.onClose, tooltip: 'Close'),
            ),

            // ── How many, and add ──
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                padding: EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, safe.bottom + Space.md),
                decoration: BoxDecoration(
                  color: paper,
                  border: Border(top: BorderSide(color: scheme.outlineVariant)),
                ),
                child: item.canOrder
                    ? Row(
                        children: [
                          QtyStepper(value: _qty, onChanged: (v) => setState(() => _qty = v)),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: RunitButton(
                              label: 'Add · ${ghs(item.price * _qty)}',
                              burst: false,
                              onPressed: () {
                                _add(item).ignore();
                              },
                            ),
                          ),
                        ],
                      )
                    : Container(
                        height: 56,
                        width: double.infinity,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: Corners.pill),
                        child: Text(
                          item.inStock ? 'This shop is closed right now' : 'Out of stock',
                          style: text.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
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

class _GlassButton extends StatelessWidget {
  const _GlassButton({required this.icon, required this.onTap, this.tooltip});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => BouncyIconButton(
        icon: icon,
        onPressed: onTap,
        tooltip: tooltip,
        color: Colors.white,
        background: const Color(0x73000000),
      );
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
      value: lightStatusIcons,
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
                    child: Center(child: NetPhoto(widget.images[i], fit: BoxFit.contain, fullSize: true)),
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
