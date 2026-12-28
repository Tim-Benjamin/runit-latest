import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'wallet_widgets.dart';

/// Earnings tab: what I made (fee − commission), a 7-day chart, what I owe
/// RunIt, and every delivery.
class EarningsScreen extends ConsumerWidget {
  const EarningsScreen({super.key, required this.onOpenDelivery});

  final ValueChanged<String> onOpenDelivery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final deliveries = ref.watch(myDeliveriesProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: deliveries.when(
          loading: () => const Center(child: LiveDot(size: 14)),
          error: (e, _) => RunitErrorView(error: e, onRetry: () => ref.invalidate(myDeliveriesProvider)),
          data: (all) {
            final done = all.where((o) => o.status == OrderStatus.delivered && o.deliveredAt != null).toList()
              ..sort((a, b) => b.deliveredAt!.compareTo(a.deliveredAt!));
            double net(RunitOrder o) => o.agreedFee - (o.commission ?? 0);
            final now = DateTime.now();
            final today = DateUtils.dateOnly(now);
            final weekStart = today.subtract(const Duration(days: 6));
            final todayTotal = done.where((o) => !o.deliveredAt!.isBefore(today)).fold<double>(0, (s, o) => s + net(o));
            final weekOrders = done.where((o) => !o.deliveredAt!.isBefore(weekStart)).toList();
            final weekTotal = weekOrders.fold<double>(0, (s, o) => s + net(o));
            final days = [
              for (var i = 6; i >= 0; i--)
                () {
                  final day = today.subtract(Duration(days: i));
                  final total = done
                      .where((o) => DateUtils.isSameDay(o.deliveredAt, day))
                      .fold<double>(0, (s, o) => s + net(o));
                  return (day, total);
                }(),
            ];

            return ListView(
              padding: EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, RunitNavScaffold.bottomSpace(context)),
              children: [
                FadeSlideIn(child: Text('Earnings', style: text.displaySmall)),
                const SizedBox(height: Space.xl),

                // ── This week ──
                FadeSlideIn(
                  delay: MotionTokens.stagger,
                  child: Container(
                    padding: const EdgeInsets.all(Space.xl),
                    decoration: const BoxDecoration(color: RunitColors.cyprus, borderRadius: Corners.card),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Last 7 days',
                            style: text.labelLarge?.copyWith(color: RunitColors.sand.withValues(alpha: 0.7))),
                        const SizedBox(height: Space.xs),
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: weekTotal),
                          duration: Motion.of(context).essential(const Duration(milliseconds: 900)),
                          curve: MotionTokens.emphasizedCurve,
                          builder: (context, v, _) => Text(ghs(v),
                              style: text.displaySmall?.copyWith(
                                  color: RunitColors.mint, fontFeatures: const [FontFeature.tabularFigures()])),
                        ),
                        Text('${weekOrders.length} deliveries · ${ghs(todayTotal)} today',
                            style: text.bodySmall?.copyWith(color: RunitColors.sand.withValues(alpha: 0.7))),
                        const SizedBox(height: Space.xl),
                        SizedBox(height: 120, child: _WeekBars(days: days)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.md),

                // ── Commission wallet ──
                FadeSlideIn(delay: MotionTokens.stagger * 2, child: const WalletCard()),
                const SizedBox(height: Space.xl),

                if ((ref.watch(myLedgerProvider).value ?? const []).isNotEmpty) ...[
                  Text('Commission history', style: text.titleLarge),
                  const SizedBox(height: Space.sm),
                  const LedgerList(),
                  const SizedBox(height: Space.xl),
                ],

                Text('Deliveries', style: text.titleLarge),
                const SizedBox(height: Space.md),
                if (done.isEmpty)
                  Text('Your completed deliveries will show here.',
                      style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                for (final (i, o) in done.indexed)
                  FadeSlideIn(
                    key: ValueKey(o.id),
                    delay: MotionTokens.stagger * i.clamp(0, 8),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: Space.sm),
                      child: _DeliveryRow(order: o, net: net(o), onTap: () => onOpenDelivery(o.id)),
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

/// Seven bars that grow in, today's highlighted.
class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.days});

  final List<(DateTime, double)> days;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final max = days.fold<double>(0, (m, d) => d.$2 > m ? d.$2 : m);
    final duration = Motion.of(context).essential(const Duration(milliseconds: 900));
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, (day, total)) in days.indexed)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: max == 0 ? 0.04 : (total / max).clamp(0.04, 1.0)),
                        duration: duration + Duration(milliseconds: 60 * i),
                        curve: MotionTokens.emphasizedCurve,
                        builder: (context, h, _) => FractionallySizedBox(
                          heightFactor: h,
                          child: Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: i == days.length - 1 ? RunitColors.mint : RunitColors.sand.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(letters[day.weekday - 1],
                      style: text.labelSmall?.copyWith(color: RunitColors.sand.withValues(alpha: 0.7))),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _DeliveryRow extends StatelessWidget {
  const _DeliveryRow({required this.order, required this.net, required this.onTap});

  final RunitOrder order;
  final double net;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final when = order.deliveredAt!;
    return PressableScale(
      pressedScale: 0.98,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: Corners.card,
        child: InkWell(
          borderRadius: Corners.card,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Row(
              children: [
                CategoryBadge(category: order.category, size: 40),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(order.title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                        '${MaterialLocalizations.of(context).formatShortMonthDay(when)} · '
                        '${TimeOfDay.fromDateTime(when).format(context)} · ${order.dropoffLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(ghs(net), style: text.titleMedium?.copyWith(color: scheme.primary)),
                    if ((order.commission ?? 0) > 0)
                      Text('−${ghs(order.commission)} fee',
                          style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
