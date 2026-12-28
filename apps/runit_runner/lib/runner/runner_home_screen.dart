import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'dispatch_listener.dart';
import 'runner_gate.dart' show runnerJustApprovedProvider;
import 'wallet_widgets.dart';

/// Active runner home: Go Online, today's numbers, the delivery in progress,
/// and the live feed of open orders on campus. While online, new orders ring.
class RunnerHomeScreen extends ConsumerStatefulWidget {
  const RunnerHomeScreen({
    super.key,
    required this.runner,
    required this.onRing,
    required this.onOpenDelivery,
    this.celebrate = false,
  });

  final RunnerProfile runner;
  final ValueChanged<OrderOffer> onRing;
  final ValueChanged<String> onOpenDelivery;

  /// Fire confetti on first frame (application just got approved).
  final bool celebrate;

  @override
  ConsumerState<RunnerHomeScreen> createState() => _RunnerHomeScreenState();
}

class _RunnerHomeScreenState extends ConsumerState<RunnerHomeScreen> {
  late bool _online = widget.runner.isOnline;
  bool _busy = false;
  final _powerKey = GlobalKey();

  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    // Realtime stops sending rows a runner can no longer see (e.g. another
    // runner took the order), so refresh the feed now and then.
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) => _reloadFeed());
    if (widget.celebrate) WidgetsBinding.instance.addPostFrameCallback((_) => _celebrate());
    // Approval landed while the app was open (see RunnerShell).
    ref.listenManual(runnerJustApprovedProvider, (_, approved) {
      if (!approved) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(runnerJustApprovedProvider.notifier).set(false);
        _celebrate();
      });
    }, fireImmediately: true);
  }

  void _celebrate() {
    if (!mounted) return;
    final size = MediaQuery.sizeOf(context);
    ParticleBurst.show(context, Offset(size.width / 2, size.height * 0.35), count: 40, power: 1.6);
    HapticFeedback.heavyImpact();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  void _reloadFeed() => ref.invalidate(campusOrdersProvider(widget.runner.campusId));

  Offset _powerCenter() {
    final box = _powerKey.currentContext?.findRenderObject();
    return box is RenderBox ? box.localToGlobal(box.size.center(Offset.zero)) : Offset.zero;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static const _askedKey = 'runit.runner_asked_push';

  Future<void> _toggle() async {
    if (_busy) return;
    final target = !_online;
    if (target && (ref.read(myWalletProvider).value?.locked ?? false)) {
      // Over the commission limit: pay first, then try again.
      HapticFeedback.heavyImpact().ignore();
      final paid = await showPayCommission(context);
      if (!paid || !mounted) return;
    }
    if (target) {
      // First time online: allow notifications + ringing over the lock screen.
      final prefs = ref.read(sharedPreferencesProvider);
      if (!(prefs.getBool(_askedKey) ?? false)) {
        await RunitPush.askPermissions(fullScreen: true);
        await prefs.setBool(_askedKey, true);
      }
    }
    setState(() {
      _busy = true;
      _online = target; // optimistic
    });
    HapticFeedback.mediumImpact().ignore();
    try {
      final result = await ref.read(runitRepositoryProvider).setOnline(target);
      if (!mounted) return;
      setState(() => _online = result);
      if (result) ParticleBurst.show(context, _powerCenter(), count: 22, power: 1.2);
    } catch (e) {
      if (!mounted) return;
      setState(() => _online = !target);
      _snack(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _take(RunitOrder order) async {
    try {
      await ref.read(ordersRepositoryProvider).accept(order.id);
    } catch (e) {
      _snack(friendlyError(e));
      _reloadFeed();
      rethrow;
    }
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) widget.onOpenDelivery(order.id);
    });
  }

  Future<void> _counter(RunitOrder order) async {
    final fee = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (context) => _CounterSheet(order: order),
    );
    if (fee == null) throw const ActionCancelled();
    try {
      await ref.read(ordersRepositoryProvider).counter(order.id, fee);
      _snack('Counter-offer of ${ghs(fee)} sent');
    } catch (e) {
      _snack(friendlyError(e));
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final me = ref.watch(currentUserIdProvider);
    final profile = ref.watch(myProfileProvider).value;
    final campus = ref
        .watch(campusesProvider)
        .value
        ?.where((c) => c.id == widget.runner.campusId)
        .firstOrNull;
    final orders = ref.watch(campusOrdersProvider(widget.runner.campusId)).value ?? const <RunitOrder>[];
    final mine = orders.where((o) => o.runnerId == me).toList();
    final active = mine.where((o) => o.status.isInProgress).firstOrNull;
    final today = DateTime.now();
    final deliveredToday = mine.where((o) =>
        o.status == OrderStatus.delivered &&
        o.deliveredAt != null &&
        DateUtils.isSameDay(o.deliveredAt, today));
    final earnedToday = deliveredToday.fold<double>(0, (sum, o) => sum + o.agreedFee - (o.commission ?? 0));
    final feed = orders.where((o) => o.status == OrderStatus.pending && o.customerId != me).toList();
    final duration = Motion.of(context).essential(MotionTokens.emphasized);
    final locked = ref.watch(myWalletProvider).value?.locked ?? false;

    // The server takes runners offline when a delivery pushes them over the limit.
    ref.listen(myWalletProvider, (prev, next) {
      final was = prev?.value?.locked ?? false;
      if (!was && (next.value?.locked ?? false) && _online) {
        setState(() => _online = false);
        _snack('You’re over the commission limit, so you’ve gone offline. Pay to continue.');
      }
    });

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: DispatchListener(
          online: _online || active != null,
          ring: _online && active == null,
          tracking: active != null,
          onRing: widget.onRing,
          child: ListView(
            padding: EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, RunitNavScaffold.bottomSpace(context)),
            children: [
              const Row(
                children: [
                  RunitWordmark(size: 24, suffix: 'Runner'),
                ],
              ),
              const SizedBox(height: Space.lg),
              const StatusRingsBar(padding: EdgeInsets.zero),
              const AnnouncementBanners(inset: 0),
              FadeSlideIn(
                child: Text('Hey ${profile?.firstName ?? 'runner'},', style: text.displaySmall),
              ),
              const SizedBox(height: Space.xs),
              AnimatedSwitcher(
                duration: duration,
                child: Text(
                  active != null
                      ? 'You’re on a delivery. Finish it to get rung again.'
                      : _online
                          ? 'You’re live on ${campus?.code ?? 'campus'}. Keep the app open to get rung.'
                          : 'Go online when you’re ready to take orders.',
                  key: ValueKey('${_online}_${active != null}'),
                  style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: Space.xl),

              // Delivery in progress takes over the top of the screen.
              AnimatedSize(
                duration: duration,
                curve: MotionTokens.emphasizedCurve,
                child: active == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(bottom: Space.xl),
                        child: _ActiveBanner(order: active, onOpen: () => widget.onOpenDelivery(active.id)),
                      ),
              ),

              AnimatedSize(
                duration: duration,
                curve: MotionTokens.emphasizedCurve,
                child: !locked
                    ? const SizedBox(width: double.infinity)
                    : const Padding(padding: EdgeInsets.only(bottom: Space.lg), child: WalletCard()),
              ),
              Center(
                child: _PowerButton(
                  key: _powerKey,
                  online: _online,
                  busy: _busy,
                  onTap: _toggle,
                ),
              ),
              const SizedBox(height: Space.xl),

              Row(
                children: [
                  Expanded(
                    child: _StatCard(label: 'Earned today', value: ghs(earnedToday), icon: Icons.payments_outlined),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: _StatCard(
                      label: 'Deliveries today',
                      value: '${deliveredToday.length}',
                      icon: Icons.inventory_2_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xl),

              // Open feed.
              Row(
                children: [
                  Text('Open orders', style: text.titleLarge),
                  const SizedBox(width: Space.sm),
                  if (feed.isNotEmpty) const LiveDot(size: 7),
                  const Spacer(),
                  Text('${feed.length}', style: text.titleMedium?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
              const SizedBox(height: Space.md),
              if (!_online)
                const _Hint(icon: Icons.power_settings_new_rounded, text: 'Go online to see and take open orders.')
              else if (feed.isEmpty)
                const _Hint(icon: Icons.hourglass_empty_rounded, text: 'No open orders right now. We’ll ring you.')
              else
                for (final (i, o) in feed.indexed)
                  FadeSlideIn(
                    key: ValueKey(o.id),
                    delay: MotionTokens.stagger * i.clamp(0, 6),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: Space.md),
                      child: _FeedCard(
                        order: o,
                        canTake: active == null,
                        onTake: () => _take(o),
                        onCounter: () => _counter(o),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActiveBanner extends StatelessWidget {
  const _ActiveBanner({required this.order, required this.onOpen});

  final RunitOrder order;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PressableScale(
      pressedScale: 0.98,
      child: GestureDetector(
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.all(Space.lg),
          decoration: const BoxDecoration(color: RunitColors.cyprus, borderRadius: Corners.card),
          child: Row(
            children: [
              const LiveDot(size: 9),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${order.title} · ${order.status.label}',
                        style: text.titleMedium?.copyWith(color: RunitColors.sand)),
                    Text('Collect ${ghs(order.amountDue)} · ${order.dropoffLabel}',
                        style: text.bodySmall?.copyWith(color: RunitColors.sand.withValues(alpha: 0.7))),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_rounded, color: RunitColors.mint),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedCard extends StatelessWidget {
  const _FeedCard({
    required this.order,
    required this.canTake,
    required this.onTake,
    required this.onCounter,
  });

  final RunitOrder order;
  final bool canTake;
  final Future<void> Function() onTake;
  final Future<void> Function() onCounter;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final minutes = DateTime.now().difference(order.createdAt).inMinutes;
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: Corners.card,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CategoryBadge(category: order.category, size: 40),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(order.description,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodyLarge),
                    Text(
                      '${order.pickupName ?? 'Any shop'} → ${order.dropoffLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(ghs(order.suggestedFee), style: text.titleLarge),
                  Text(minutes < 1 ? 'just now' : '${minutes}m ago',
                      style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ],
          ),
          if (order.itemBudget > 0) ...[
            const SizedBox(height: Space.sm),
            Text('Front up to ${ghs(order.itemBudget)} for items',
                style: text.bodySmall?.copyWith(color: RunitColors.amber, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: Space.md),
          Row(
            children: [
              Expanded(
                child: RunitButton(
                  label: 'Counter',
                  height: 46,
                  variant: RunitButtonVariant.secondary,
                  burst: false,
                  onPressed: canTake ? onCounter : null,
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                flex: 2,
                child: RunitButton(label: 'Take it', height: 46, onPressed: canTake ? onTake : null),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CounterSheet extends StatefulWidget {
  const _CounterSheet({required this.order});

  final RunitOrder order;

  @override
  State<_CounterSheet> createState() => _CounterSheetState();
}

class _CounterSheetState extends State<_CounterSheet> {
  late double _fee = widget.order.suggestedFee + 1;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final min = widget.order.suggestedFee + 0.5;
    final max = widget.order.suggestedFee * 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Counter-offer', style: text.headlineSmall),
          const SizedBox(height: Space.xs),
          Text('Suggested fee is ${ghs(widget.order.suggestedFee)}. The customer decides.',
              style: text.bodyMedium),
          const SizedBox(height: Space.xl),
          Center(child: Text(ghs(_fee), style: text.displaySmall)),
          Slider(
            value: _fee.clamp(min, max),
            min: min,
            max: max <= min ? min + 1 : max,
            divisions: ((max - min) * 2).round().clamp(1, 200),
            onChanged: (v) {
              HapticFeedback.selectionClick();
              setState(() => _fee = (v * 2).round() / 2);
            },
          ),
          const SizedBox(height: Space.md),
          RunitButton(
            label: 'Send ${ghs(_fee)}',
            burst: false,
            onPressed: () => Navigator.pop(context, _fee),
          ),
        ],
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: Corners.card),
      child: Row(
        children: [
          Icon(icon, color: scheme.onSurfaceVariant),
          const SizedBox(width: Space.md),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

/// Big circular power toggle. Online: mint, glowing, with pulse rings.
class _PowerButton extends StatefulWidget {
  const _PowerButton({
    super.key,
    required this.online,
    required this.busy,
    required this.onTap,
  });

  final bool online;
  final bool busy;
  final VoidCallback onTap;

  @override
  State<_PowerButton> createState() => _PowerButtonState();
}

class _PowerButtonState extends State<_PowerButton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_PowerButton old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.online && Motion.of(context).decorative) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final motion = Motion.of(context);
    final duration = motion.essential(MotionTokens.emphasized);
    const size = 190.0;
    final on = widget.online;

    return Semantics(
      button: true,
      toggled: on,
      label: on ? 'You are online. Tap to go offline.' : 'You are offline. Tap to go online.',
      child: SizedBox.square(
        dimension: size + 80,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Pulse rings radiating out while online.
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, _) => CustomPaint(
                size: const Size.square(size + 80),
                painter: _PulsePainter(_pulse.value, active: _pulse.isAnimating),
              ),
            ),
            PressableScale(
              pressedScale: 0.92,
              child: GestureDetector(
                onTap: widget.busy ? null : widget.onTap,
                child: AnimatedContainer(
                  duration: duration,
                  curve: MotionTokens.emphasizedCurve,
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: on
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF2EE6C1), RunitColors.mint, Color(0xFF00A88B)],
                          )
                        : null,
                    color: on ? null : scheme.surfaceContainerHigh,
                    border: Border.all(
                      color: on ? Colors.white.withValues(alpha: 0.5) : scheme.outline,
                      width: on ? 4 : 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: RunitColors.mint.withValues(alpha: on ? 0.45 : 0),
                        blurRadius: 40,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedSwitcher(
                        duration: duration,
                        transitionBuilder: (child, a) => RotationTransition(
                          turns: Tween<double>(begin: 0.5, end: 1).animate(a),
                          child: ScaleTransition(scale: a, child: child),
                        ),
                        child: widget.busy
                            ? SizedBox(
                                key: const ValueKey('busy'),
                                width: 44,
                                height: 44,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: on ? RunitColors.cyprusInk : scheme.primary,
                                ),
                              )
                            : Icon(
                                on ? Icons.bolt_rounded : Icons.power_settings_new_rounded,
                                key: ValueKey(on),
                                size: 56,
                                color: on ? RunitColors.cyprusInk : scheme.onSurface,
                              ),
                      ),
                      const SizedBox(height: Space.sm),
                      AnimatedDefaultTextStyle(
                        duration: duration,
                        style: (text.titleMedium ?? const TextStyle()).copyWith(
                          color: on ? RunitColors.cyprusInk : scheme.onSurface,
                        ),
                        child: Text(on ? 'Online' : 'Go online'),
                      ),
                    ],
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

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.t, {required this.active});

  final double t;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) return;
    final center = size.center(Offset.zero);
    const base = 95.0;
    for (final lag in [0.0, 0.5]) {
      final p = (t + lag) % 1.0;
      canvas.drawCircle(
        center,
        base + 40 * Curves.easeOut.transform(p),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - p) + 0.5
          ..color = RunitColors.mint.withValues(alpha: 0.5 * (1 - p)),
      );
    }
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.t != t || old.active != active;
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: scheme.primary),
            const SizedBox(height: Space.md),
            Text(value, style: text.headlineSmall),
            Text(label, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
