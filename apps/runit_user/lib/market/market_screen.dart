import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'market_cards.dart';
import 'market_widgets.dart' show lightStatusIcons;

/// The Shop tab: a street of storefronts, then everything they sell.
///
/// The green header holds search and categories; its icons fold away as you
/// scroll. The cart button lives beside the navigation pill (see UserShell).
class MarketScreen extends ConsumerStatefulWidget {
  const MarketScreen({super.key, required this.onOpenItem, required this.onOpenShop});

  final OpenItem onOpenItem;
  final OpenShop onOpenShop;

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
    final text = Theme.of(context).textTheme;
    final browsing = _query == null && _kind == null;
    final shops = ref.watch(marketShopsProvider(_shopsQuery));
    final items = ref.watch(marketItemsProvider(_itemsQuery));
    // Only categories that have a shop, so no tap leads to an empty page.
    final street = ref.watch(marketShopsProvider((kind: null, search: null))).value ?? const <Shop>[];
    final kinds = [
      for (final k in ShopKind.values)
        if (k == _kind || street.any((s) => s.kind == k)) k,
    ];
    final campus = ref.watch(myCampusProvider).value;
    final revealKey = '${_kind?.name}/$_query';
    final header = _HeaderDelegate(
      top: MediaQuery.paddingOf(context).top,
      scale: MediaQuery.textScalerOf(context).scale(1).clamp(1.0, _HeaderDelegate.maxScale),
      builder: (fold) => _Header(
        fold: fold,
        campus: campus?.name ?? 'your campus',
        search: _search,
        onSearch: _onSearch,
        kinds: kinds,
        kind: _kind,
        onKind: (k) {
          HapticFeedback.selectionClick();
          setState(() => _kind = k);
        },
      ),
    );
    // Two storefronts side by side on a phone.
    final storeWidth =
        ((MediaQuery.sizeOf(context).width - Space.gutter * 2 - Space.md) / 2).clamp(150.0, 220.0);

    Widget title(String label) => SliverPadding(
          padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xl, Space.gutter, Space.md),
          sliver: SliverToBoxAdapter(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.headlineSmall),
          ),
        );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightStatusIcons,
      child: Scaffold(
        body: RefreshIndicator(
          onRefresh: _refresh,
          edgeOffset: header.maxExtent,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPersistentHeader(pinned: true, delegate: header),

              // ── The street ──
              if (shops.value case final list? when list.isNotEmpty) ...[
                title(browsing ? 'Shops on your street' : 'Shops'),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: StorefrontCard.heightFor(context),
                    child: ListView.separated(
                      key: ValueKey('street/$revealKey'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const SizedBox(width: Space.md),
                      itemBuilder: (_, i) => StorefrontCard(
                        key: ValueKey(list[i].id),
                        shop: list[i],
                        width: storeWidth,
                        delay: MotionTokens.stagger * i.clamp(0, 4),
                        onOpen: widget.onOpenShop,
                      ),
                    ),
                  ),
                ),
              ],

              // ── Items ──
              title(
                _query != null
                    ? 'Results for “$_query”'
                    : _kind == null
                        ? 'Popular right now'
                        : _kind!.label,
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
                    ? [SliverToBoxAdapter(child: _EmptyMarket(searching: !browsing))]
                    : [
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                          sliver: list.length == 1
                              // Alone in a grid it would leave half the row empty.
                              ? SliverToBoxAdapter(
                                  child: MenuRow(item: list.first, onOpen: widget.onOpenItem, showShop: true),
                                )
                              : ItemGrid(items: list, onOpen: widget.onOpenItem, revealKey: revealKey),
                        ),
                      ],
              ),
              SliverToBoxAdapter(child: SizedBox(height: RunitNavScaffold.bottomSpace(context) + Space.lg)),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Header ─────────────────────────────────────────────────────────────────

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  const _HeaderDelegate({required this.top, required this.scale, required this.builder});

  final double top;
  final double scale;

  /// Gets 0 (open) to 1 (icons folded away).
  final Widget Function(double fold) builder;

  static const maxScale = 1.3;
  static const icon = 52.0;
  static const search = 48.0;

  static double placeHeight(double scale) => 50 * scale;
  static double labelHeight(double scale) => 34 * scale;

  @override
  double get minExtent => top + 12 + placeHeight(scale) + 10 + search + 12 + labelHeight(scale) + 8;

  @override
  double get maxExtent => minExtent + icon;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      SizedBox.expand(child: builder((shrinkOffset / icon).clamp(0.0, 1.0)));

  @override
  bool shouldRebuild(_HeaderDelegate old) => true;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.fold,
    required this.campus,
    required this.search,
    required this.onSearch,
    required this.kinds,
    required this.kind,
    required this.onKind,
  });

  final double fold;
  final String campus;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final List<ShopKind> kinds;
  final ShopKind? kind;
  final ValueChanged<ShopKind?> onKind;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, _HeaderDelegate.maxScale);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _HeaderDelegate.maxScale,
      child: Container(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 12),
        decoration: BoxDecoration(
          color: dark ? RunitColors.cyprusDeep : RunitColors.cyprus,
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _HeaderDelegate.placeHeight(scale),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Delivering around',
                      maxLines: 1,
                      style: TextStyle(color: Color(0xFFB9D3CD), fontSize: 13, height: 1.35),
                    ),
                    Text(
                      campus,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.headlineSmall?.copyWith(color: RunitColors.sand, fontSize: 22, height: 1.25),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: SizedBox(
                height: _HeaderDelegate.search,
                child: _SearchField(controller: search, onChanged: onSearch),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                children: [
                  for (final k in [null, ...kinds])
                    _KindButton(kind: k, selected: k == kind, fold: fold, scale: scale, onTap: () => onKind(k)),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _KindButton extends StatelessWidget {
  const _KindButton({
    required this.kind,
    required this.selected,
    required this.fold,
    required this.scale,
    required this.onTap,
  });

  final ShopKind? kind;
  final bool selected;
  final double fold;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context).essential(MotionTokens.standard);
    return Semantics(
      button: true,
      selected: selected,
      child: PressableScale(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 68),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                ClipRect(
                  child: Align(
                    heightFactor: 1 - fold,
                    widthFactor: 1,
                    child: Opacity(
                      opacity: (1 - fold * 1.5).clamp(0.0, 1.0),
                      child: AnimatedContainer(
                        duration: duration,
                        width: _HeaderDelegate.icon,
                        height: _HeaderDelegate.icon,
                        decoration: BoxDecoration(
                          color: selected ? RunitColors.mint : RunitColors.cyprusSoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          kind?.icon ?? Icons.storefront_rounded,
                          size: 24,
                          color: selected ? RunitColors.cyprusInk : RunitColors.sand,
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  height: _HeaderDelegate.labelHeight(scale),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: IntrinsicWidth(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          kind?.label ?? 'All',
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : const Color(0xFFC9DDD8),
                          ),
                        ),
                        const SizedBox(height: 3),
                        AnimatedContainer(
                          duration: duration,
                          height: 3,
                          decoration: BoxDecoration(
                            color: selected ? RunitColors.mint : RunitColors.mint.withValues(alpha: 0),
                            borderRadius: Corners.pill,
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
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    // Always light: it sits on the green header in both themes.
    const shape = OutlineInputBorder(borderRadius: BorderRadius.all(Corners.md), borderSide: BorderSide.none);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, v, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        textAlignVertical: TextAlignVertical.center,
        cursorColor: RunitColors.cyprus,
        style: const TextStyle(color: RunitColors.ink, fontSize: 16),
        decoration: InputDecoration(
          hintText: 'Search jollof, printing, earbuds',
          hintStyle: const TextStyle(color: RunitColors.muted, fontSize: 16),
          hintMaxLines: 1,
          prefixIcon: const Icon(Icons.search_rounded, color: RunitColors.cyprus),
          suffixIcon: v.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                  icon: const Icon(Icons.close_rounded, color: RunitColors.cyprus),
                ),
          filled: true,
          fillColor: RunitColors.sand,
          border: shape,
          enabledBorder: shape,
          focusedBorder: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Corners.md),
            borderSide: BorderSide(color: RunitColors.mint, width: 2),
          ),
          contentPadding: EdgeInsets.zero,
        ),
      ),
    );
  }
}

// ── Loading and empty ──────────────────────────────────────────────────────

class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton();

  @override
  Widget build(BuildContext context) {
    final box = BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Row(
        children: [
          for (var i = 0; i < 2; i++) ...[
            if (i > 0) const SizedBox(width: Space.md),
            Expanded(child: AspectRatio(aspectRatio: 1, child: DecoratedBox(decoration: box))),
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
      padding: const EdgeInsets.fromLTRB(Space.xxl, Space.md, Space.xxl, Space.xl),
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
