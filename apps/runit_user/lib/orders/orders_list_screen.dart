import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

/// Opens an order; [origin] is the tapped card, so the page can grow out of it.
typedef OpenOrder = void Function(RunitOrder order, MorphOrigin? origin);

enum _Filter { all, active, past }

/// Orders tab: everything I've ordered, newest first, live.
class OrdersListScreen extends ConsumerStatefulWidget {
  const OrdersListScreen({super.key, required this.onOpen});

  final OpenOrder onOpen;

  @override
  ConsumerState<OrdersListScreen> createState() => _OrdersListScreenState();
}

class _OrdersListScreenState extends ConsumerState<OrdersListScreen> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(myOrdersProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final motion = Motion.of(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: orders.when(
          loading: () => const Center(child: LiveDot(size: 14)),
          error: (e, _) => RunitErrorView(error: e, onRetry: () => ref.invalidate(myOrdersProvider)),
          data: (all) {
            final list = switch (_filter) {
              _Filter.all => all,
              _Filter.active => all.where((o) => o.status.isActive).toList(),
              _Filter.past => all.where((o) => o.status.isClosed).toList(),
            };
            return ListView(
              padding: EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, RunitNavScaffold.bottomSpace(context)),
              children: [
                FadeSlideIn(child: Text('Your orders', style: text.displaySmall)),
                const SizedBox(height: Space.lg),
                FadeSlideIn(
                  delay: MotionTokens.stagger,
                  child: _FilterBar(
                    value: _filter,
                    counts: {
                      _Filter.all: all.length,
                      _Filter.active: all.where((o) => o.status.isActive).length,
                      _Filter.past: all.where((o) => o.status.isClosed).length,
                    },
                    onChanged: (f) => setState(() => _filter = f),
                  ),
                ),
                const SizedBox(height: Space.lg),
                AnimatedSwitcher(
                  duration: motion.essential(MotionTokens.standard),
                  child: list.isEmpty
                      ? Padding(
                          key: ValueKey('empty-$_filter'),
                          padding: const EdgeInsets.only(top: Space.xxl),
                          child: Column(
                            children: [
                              Icon(Icons.receipt_long_outlined, size: 48, color: scheme.outline),
                              const SizedBox(height: Space.md),
                              Text(
                                switch (_filter) {
                                  _Filter.active => 'Nothing in progress right now.',
                                  _Filter.past => 'Finished orders will show here.',
                                  _Filter.all => 'No orders yet. Your first one is a tap away.',
                                },
                                style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        )
                      : Column(
                          key: ValueKey('list-$_filter'),
                          children: [
                            for (final (i, order) in list.indexed)
                              FadeSlideIn(
                                key: ValueKey(order.id),
                                delay: MotionTokens.stagger * i.clamp(0, 8),
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: Space.md),
                                  child: OrderCard(order: order, onOpen: (origin) => widget.onOpen(order, origin)),
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.value, required this.counts, required this.onChanged});

  final _Filter value;
  final Map<_Filter, int> counts;
  final ValueChanged<_Filter> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final duration = Motion.of(context).essential(MotionTokens.standard);
    const labels = {_Filter.all: 'All', _Filter.active: 'In progress', _Filter.past: 'Past'};
    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: Corners.pill),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth / _Filter.values.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: duration,
                curve: MotionTokens.emphasizedCurve,
                left: w * value.index,
                width: w,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: scheme.surface, borderRadius: Corners.pill, boxShadow: const [
                    BoxShadow(color: Color(0x1A000000), blurRadius: 8, offset: Offset(0, 2)),
                  ]),
                ),
              ),
              Row(
                children: [
                  for (final f in _Filter.values)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onChanged(f);
                        },
                        child: Center(
                          child: Text(
                            (counts[f] ?? 0) > 0 && f != _Filter.all ? '${labels[f]} · ${counts[f]}' : labels[f]!,
                            style: text.labelLarge?.copyWith(
                              fontWeight: f == value ? FontWeight.w800 : FontWeight.w600,
                              color: f == value ? scheme.primary : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Compact order row used in lists and on the home screen.
class OrderCard extends StatelessWidget {
  const OrderCard({super.key, required this.order, required this.onOpen, this.highlight = false});

  final RunitOrder order;
  final ValueChanged<MorphOrigin?> onOpen;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final when = order.createdAt;
    final time = '${MaterialLocalizations.of(context).formatShortMonthDay(when)} · '
        '${TimeOfDay.fromDateTime(when).format(context)}';
    final color = highlight ? scheme.primaryContainer : scheme.surfaceContainerLow;

    return PressableScale(
      pressedScale: 0.98,
      child: Builder(
        builder: (cardContext) => Material(
          color: color,
          shape: RoundedRectangleBorder(
            borderRadius: Corners.card,
            side: BorderSide(
              color: highlight ? scheme.primary.withValues(alpha: 0.4) : scheme.outlineVariant,
            ),
          ),
          child: InkWell(
            borderRadius: Corners.card,
            onTap: () {
              HapticFeedback.selectionClick();
              onOpen(MorphOrigin.fromContext(cardContext, color: color, radius: 24));
            },
            child: Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Row(
                children: [
                  CategoryBadge(category: order.category),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(order.title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            const Spacer(),
                            if (order.status.isActive) const LiveDot(size: 6),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          order.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: Space.sm),
                        Row(
                          children: [
                            OrderStatusPill(status: order.status),
                            const Spacer(),
                            Text(time, style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                          ],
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
    );
  }
}
