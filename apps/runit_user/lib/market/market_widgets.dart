import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

const heartPink = Color(0xFFFF4D6D);

/// Status bar icons for dark and light page tops. (Only the status bar: the
/// ready-made styles also repaint Android's navigation bar.)
const lightStatusIcons = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
);
const darkStatusIcons = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
);

/// Network photo that fades in over a soft shimmer, with a quiet fallback.
class NetPhoto extends StatelessWidget {
  const NetPhoto(this.url, {super.key, this.fit = BoxFit.cover, this.icon = Icons.image_outlined, this.fullSize = false});

  final String? url;
  final BoxFit fit;
  final IconData icon;

  /// Keep every pixel (for zooming in).
  final bool fullSize;

  /// Photos are decoded close to the size they're shown at, which saves a lot
  /// of memory on cheaper phones. A few fixed sizes, so a photo isn't decoded
  /// again each time its box changes by a pixel.
  static const _widths = [160, 320, 480, 720, 1080];

  static int? _decodeWidth(BuildContext context, BoxConstraints box) {
    if (!box.hasBoundedWidth) return null;
    // Wide photos are cropped to fill, so leave some room.
    final want = box.maxWidth * MediaQuery.devicePixelRatioOf(context) * 1.3;
    return _widths.where((w) => w >= want).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: Center(child: Icon(icon, color: scheme.onSurfaceVariant.withValues(alpha: 0.5), size: 34)),
    );
    final u = url;
    if (u == null || u.isEmpty) return fallback;
    final fade = Motion.of(context).essential(const Duration(milliseconds: 280));
    Widget photo(int? width) => Image.network(
          u,
          cacheWidth: width,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          frameBuilder: (context, child, frame, sync) {
            if (sync) return child;
            return Stack(
              fit: StackFit.expand,
              children: [
                const _Shimmer(),
                AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: fade, curve: Curves.easeOut, child: child),
              ],
            );
          },
          errorBuilder: (_, _, _) => fallback,
        );
    if (fullSize) return photo(null);
    return LayoutBuilder(builder: (context, box) => photo(_decodeWidth(context, box)));
  }
}

class _Shimmer extends StatefulWidget {
  const _Shimmer();

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context).decorative) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHigh;
    final hi = scheme.surfaceContainerHighest;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-1 + 3 * _c.value - 1, 0),
              end: Alignment(-1 + 3 * _c.value, 0),
              colors: [base, hi, base],
            ),
          ),
        ),
      ),
    );
  }
}

/// Swipeable photos with stretchy page dots. Double-tap likes.
class PhotoCarousel extends StatefulWidget {
  const PhotoCarousel({
    super.key,
    required this.images,
    this.onTap,
    this.onDoubleTap,
    this.controller,
    this.onPage,
    this.dotsBottom = 10,
    this.dotsTop,
    this.zoomable = false,
  });

  final List<String> images;
  final ValueChanged<int>? onTap;
  final VoidCallback? onDoubleTap;
  final PageController? controller;
  final ValueChanged<int>? onPage;
  final double dotsBottom;

  /// Put the dots at the top instead (when text covers the bottom).
  final double? dotsTop;
  final bool zoomable;

  @override
  State<PhotoCarousel> createState() => _PhotoCarouselState();
}

class _PhotoCarouselState extends State<PhotoCarousel> {
  late final PageController _own = PageController();
  PageController get _pc => widget.controller ?? _own;
  final _page = ValueNotifier<double>(0);
  final _hearts = <Key>[];

  @override
  void initState() {
    super.initState();
    _pc.addListener(_onScroll);
  }

  void _onScroll() {
    if (_pc.hasClients && _pc.position.haveDimensions) _page.value = _pc.page ?? 0;
  }

  @override
  void dispose() {
    _pc.removeListener(_onScroll);
    _own.dispose();
    _page.dispose();
    super.dispose();
  }

  void _doubleTap() {
    final cb = widget.onDoubleTap;
    if (cb == null) return;
    HapticFeedback.lightImpact();
    cb();
    if (Motion.of(context).decorative) setState(() => _hearts.add(UniqueKey()));
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    if (images.isEmpty) return const NetPhoto(null, icon: Icons.shopping_bag_outlined);
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          controller: _pc,
          itemCount: images.length,
          onPageChanged: widget.onPage,
          physics: images.length > 1 ? const BouncingScrollPhysics() : const NeverScrollableScrollPhysics(),
          itemBuilder: (context, i) {
            // A gentle parallax: the photo drifts slower than the page.
            Widget photo = ValueListenableBuilder<double>(
              valueListenable: _page,
              builder: (_, page, child) => ClipRect(
                child: Transform.translate(offset: Offset((page - i) * 60, 0), child: Transform.scale(scale: 1.12, child: child)),
              ),
              child: NetPhoto(images[i]),
            );
            if (widget.zoomable) photo = InteractiveViewer(minScale: 1, maxScale: 4, child: photo);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap == null ? null : () => widget.onTap!(i),
              onDoubleTap: widget.onDoubleTap == null ? null : _doubleTap,
              child: photo,
            );
          },
        ),
        for (final k in _hearts)
          IgnorePointer(
            child: Center(
              child: _BigHeart(key: k, onDone: () => setState(() => _hearts.remove(k))),
            ),
          ),
        if (images.length > 1)
          Positioned(
            left: 0,
            right: 0,
            top: widget.dotsTop,
            bottom: widget.dotsTop == null ? widget.dotsBottom : null,
            child: IgnorePointer(child: PageDots(count: images.length, page: _page)),
          ),
      ],
    );
  }
}

/// Dots that stretch toward the next page as you swipe.
class PageDots extends StatelessWidget {
  const PageDots({super.key, required this.count, required this.page, this.color = Colors.white});

  final int count;
  final ValueListenable<double> page;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: page,
      builder: (_, p, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            Builder(builder: (_) {
              final near = (1 - (p - i).abs()).clamp(0.0, 1.0);
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: 6 + 12 * near,
                height: 6,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.5 + 0.5 * near),
                  borderRadius: Corners.pill,
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _BigHeart extends StatefulWidget {
  const _BigHeart({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<_BigHeart> createState() => _BigHeartState();
}

class _BigHeartState extends State<_BigHeart> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final v = _c.value;
        final scale = v < 0.35 ? Curves.elasticOut.transform((v / 0.35).clamp(0.0, 1.0)) * 1.1 : 1.1 + (v - 0.35) * 0.4;
        final opacity = v < 0.7 ? 1.0 : 1 - (v - 0.7) / 0.3;
        return Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, v > 0.6 ? -(v - 0.6) * 120 : 0),
            child: Transform.scale(
              scale: scale,
              child: const Icon(Icons.favorite_rounded, color: Colors.white, size: 96, shadows: [
                Shadow(color: Color(0x66000000), blurRadius: 24),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Heart that pops with a burst of confetti when liked.
class LikeHeart extends StatefulWidget {
  const LikeHeart({super.key, required this.liked, required this.onTap, this.size = 24, this.onPhoto = false, this.count});

  final bool liked;
  final Future<void> Function() onTap;
  final double size;
  final bool onPhoto;
  final int? count;

  @override
  State<LikeHeart> createState() => _LikeHeartState();
}

class _LikeHeartState extends State<LikeHeart> with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), value: 1);

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    final willLike = !widget.liked;
    HapticFeedback.lightImpact().ignore();
    _pop.duration = Motion.of(context).essential(const Duration(milliseconds: 700));
    unawaited(_pop.forward(from: 0));
    if (willLike) {
      final box = context.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        ParticleBurst.show(
          context,
          box.localToGlobal(box.size.center(Offset.zero)),
          colors: const [heartPink, Color(0xFFFF8FA3), RunitColors.amber, RunitColors.mint],
          count: 12,
          power: 0.7,
        );
      }
    }
    try {
      await widget.onTap();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final idle = widget.onPhoto ? Colors.white : scheme.onSurface;
    final heart = AnimatedBuilder(
      animation: _pop,
      builder: (_, child) {
        final v = _pop.value;
        final s = v >= 1 ? 1.0 : (widget.liked ? 0.5 + Curves.elasticOut.transform(v) * 0.5 : 1 - 0.25 * (1 - v));
        return Transform.scale(scale: s, child: child);
      },
      child: Icon(
        widget.liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: widget.liked ? heartPink : idle,
        size: widget.size,
        shadows: widget.onPhoto ? const [Shadow(color: Color(0x55000000), blurRadius: 8)] : null,
      ),
    );
    return Semantics(
      button: true,
      label: widget.liked ? 'Unlike' : 'Like',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: widget.count == null
              ? heart
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  heart,
                  const SizedBox(width: 6),
                  RollingCount(
                    value: widget.count!,
                    style: TextStyle(fontWeight: FontWeight.w800, color: widget.onPhoto ? Colors.white : scheme.onSurface),
                  ),
                ]),
        ),
      ),
    );
  }
}

/// GH₵30.00  ~~GH₵35.00~~  −14%
class PriceTag extends StatelessWidget {
  const PriceTag({super.key, required this.item, this.big = false});

  final ShopItem item;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final off = item.percentOff;
    if (!big) {
      // Cards: always one line (the % badge is already on the photo).
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            ghs(item.price),
            maxLines: 1,
            style: text.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: scheme.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (item.compareAtPrice != null) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                ghs(item.compareAtPrice),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant, decoration: TextDecoration.lineThrough),
              ),
            ),
          ],
        ],
      );
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 2,
      children: [
        Text(
          ghs(item.price),
          style: (big ? text.headlineSmall : text.titleSmall)?.copyWith(
            fontWeight: FontWeight.w800,
            color: scheme.primary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (item.compareAtPrice != null)
          Text(
            ghs(item.compareAtPrice),
            style: (big ? text.bodyMedium : text.labelSmall)?.copyWith(
              color: scheme.onSurfaceVariant,
              decoration: TextDecoration.lineThrough,
            ),
          ),
        if (off != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: RunitColors.mint.withValues(alpha: 0.18), borderRadius: Corners.pill),
            child: Text('−$off%', style: text.labelSmall?.copyWith(fontWeight: FontWeight.w800, color: const Color(0xFF00806A))),
          ),
        if (big && item.unit != null)
          Text(item.unit!, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
  }
}

/// − 2 +
class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.value, required this.onChanged, this.min = 1, this.max = 20, this.compact = false});

  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = compact ? 32.0 : 44.0;
    Widget btn(IconData icon, int next, bool enabled) => PressableScale(
          child: Material(
            color: enabled ? scheme.surfaceContainerHighest : scheme.surfaceContainerHigh,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      onChanged(next);
                    }
                  : null,
              child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, size: compact ? 16 : 20, color: enabled ? scheme.onSurface : scheme.outline),
              ),
            ),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        btn(value <= min + 1 && min == 0 ? Icons.delete_outline_rounded : Icons.remove_rounded, value - 1, value > min),
        SizedBox(
          width: compact ? 30 : 40,
          // As tall as the number: without this it fills all the height it is
          // offered, and the bar it sits in covers the page.
          child: Center(
            heightFactor: 1,
            child: RollingCount(
              value: value,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: compact ? 14 : 18, color: scheme.onSurface),
            ),
          ),
        ),
        btn(Icons.add_rounded, value + 1, value < max),
      ],
    );
  }
}

/// Little round shop logo (or its first letter).
class ShopLogo extends StatelessWidget {
  const ShopLogo({super.key, required this.name, this.url, this.size = 28, this.radius});

  final String name;
  final String? url;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius ?? size * 0.3);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: RunitColors.cyprus,
        borderRadius: r,
        border: Border.all(color: Colors.white, width: size > 40 ? 3 : 1.5),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6)],
      ),
      clipBehavior: Clip.antiAlias,
      child: url != null
          ? NetPhoto(url, icon: Icons.storefront_rounded)
          : Center(
              child: Text(
                name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                style: TextStyle(color: RunitColors.sand, fontWeight: FontWeight.w800, fontSize: size * 0.42),
              ),
            ),
    );
  }
}

/// Reads this person's live likes/views for an item.
Engagement watchItemEngagement(WidgetRef ref, ShopItem item) {
  final e = ref.watch(engagementProvider.select((m) => m['item:${item.id}']));
  return e ?? item.engagement;
}

Engagement watchShopEngagement(WidgetRef ref, Shop shop) {
  final e = ref.watch(engagementProvider.select((m) => m['shop:${shop.id}']));
  return e ?? shop.engagement;
}
