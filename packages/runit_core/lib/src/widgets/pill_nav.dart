import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../theme/runit_tokens.dart';

@immutable
class PillNavItem {
  const PillNavItem({
    required this.icon,
    required this.label,
    IconData? activeIcon,
    this.badge = 0,
  }) : activeIcon = activeIcon ?? icon;

  final IconData icon;
  final IconData activeIcon;
  final String label;

  /// Shown as a small count bubble when above zero.
  final int badge;
}

/// RunIt's floating pill navigation bar.
///
/// * the highlight slides like a drop of liquid: its leading edge races
///   ahead, the trailing edge catches up;
/// * the chosen icon pops, its label brightens;
/// * [hidden] tucks the bar below the screen (used while scrolling down).
class FloatingPillNav extends StatefulWidget {
  const FloatingPillNav({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    this.hidden = false,
    this.action,
    this.showAction = false,
  });

  final List<PillNavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final bool hidden;

  /// A round button beside the pill (the cart). The pill makes room for it
  /// while [showAction] is true. It stays when the pill hides.
  final Widget? action;
  final bool showAction;

  static const height = 68.0;

  @override
  State<FloatingPillNav> createState() => _FloatingPillNavState();
}

class _FloatingPillNavState extends State<FloatingPillNav> with SingleTickerProviderStateMixin {
  late final AnimationController _move = AnimationController(vsync: this, value: 1);
  late int _from = widget.index;

  static const _spring = Cubic(0.2, 1.25, 0.4, 1);

  @override
  void didUpdateWidget(FloatingPillNav old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _from = old.index;
      _move.duration = Motion.of(context).essential(const Duration(milliseconds: 520));
      _move.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? RunitColors.cyprusDeep : RunitColors.cyprus;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final count = widget.items.length;

    final below = bottom + Space.md;
    final pill = AnimatedSlide(
      // Far enough to take the shadow off screen too.
      offset: widget.hidden ? Offset(0, 1 + (below + 32) / FloatingPillNav.height) : Offset.zero,
      duration: motion.essential(MotionTokens.standard),
      curve: widget.hidden ? MotionTokens.exitCurve : MotionTokens.emphasizedCurve,
      child: Container(
        height: FloatingPillNav.height,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: Corners.pill,
          boxShadow: [
            BoxShadow(color: RunitColors.cyprusInk.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 10)),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slot = constraints.maxWidth / count;
            return AnimatedBuilder(
              animation: _move,
              builder: (context, _) {
                final t = _move.value;
                final goingRight = widget.index >= _from;
                // Leading edge fast, trailing edge slow → a stretchy blob.
                final fast = Curves.easeOutCubic.transform(t);
                final slow = Curves.easeInOutCubic.transform(t);
                final fromL = _from * slot, toL = widget.index * slot;
                final fromR = fromL + slot, toR = toL + slot;
                final left = fromL + (toL - fromL) * (goingRight ? slow : fast);
                final right = fromR + (toR - fromR) * (goingRight ? fast : slow);

                return Stack(
                  children: [
                    Positioned(
                      left: left,
                      width: (right - left).clamp(slot * 0.5, constraints.maxWidth),
                      top: 0,
                      bottom: 0,
                      child: Container(
                        decoration: BoxDecoration(
                          color: RunitColors.sand.withValues(alpha: dark ? 0.14 : 0.16),
                          borderRadius: Corners.pill,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < count; i++)
                          Expanded(
                            child: _NavButton(
                              item: widget.items[i],
                              selected: i == widget.index,
                              onTap: () {
                                if (i == widget.index) return;
                                HapticFeedback.selectionClick();
                                widget.onTap(i);
                              },
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );

    final action = widget.action;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, below),
      child: Row(
        children: [
          Expanded(child: pill),
          if (action != null)
            TweenAnimationBuilder<double>(
              tween: Tween<double>(end: widget.showAction ? 1 : 0),
              duration: motion.essential(const Duration(milliseconds: 450)),
              // The pill makes room while the button springs up from below.
              builder: (_, v, child) => SizedBox(
                width: (FloatingPillNav.height + Space.sm) * MotionTokens.emphasizedCurve.transform(v),
                height: FloatingPillNav.height,
                child: OverflowBox(
                  alignment: Alignment.centerRight,
                  minWidth: FloatingPillNav.height,
                  maxWidth: FloatingPillNav.height,
                  child: IgnorePointer(
                    ignoring: !widget.showAction,
                    child: ExcludeSemantics(
                      excluding: !widget.showAction,
                      child: Transform.translate(
                        offset: Offset(0, (FloatingPillNav.height + below + 32) * (1 - _spring.transform(v))),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
              child: action,
            ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected, required this.onTap});

  final PillNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    final text = Theme.of(context).textTheme;
    final duration = motion.essential(MotionTokens.standard);
    final color = selected ? RunitColors.mint : RunitColors.sand.withValues(alpha: 0.7);

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                // Pop on select: overshoot then settle.
                TweenAnimationBuilder<double>(
                  key: ValueKey(selected),
                  tween: Tween(begin: selected ? 0.6 : 1, end: 1),
                  duration: motion.essential(const Duration(milliseconds: 520)),
                  curve: Curves.elasticOut,
                  builder: (context, s, child) => Transform.scale(scale: s, child: child),
                  child: Icon(selected ? item.activeIcon : item.icon, color: color, size: 24),
                ),
                if (item.badge > 0)
                  Positioned(
                    right: -8,
                    top: -4,
                    child: AnimatedScale(
                      scale: 1,
                      duration: duration,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: RunitColors.amber,
                          borderRadius: Corners.pill,
                          border: Border.all(color: RunitColors.cyprus, width: 2),
                        ),
                        child: Text('${item.badge}',
                            style: text.labelSmall?.copyWith(
                                color: RunitColors.cyprusInk, fontWeight: FontWeight.w800, fontSize: 10)),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: duration,
              style: (text.labelSmall ?? const TextStyle()).copyWith(
                color: color,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: 0.2,
              ),
              child: Text(item.label, maxLines: 1),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shell for tabbed apps: the tabs (kept alive, fading through) with the
/// floating pill on top. The pill hides while you scroll down and comes back
/// when you scroll up or switch tabs.
class RunitNavScaffold extends StatefulWidget {
  const RunitNavScaffold({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    required this.body,
    this.action,
    this.showAction = false,
  });

  final List<PillNavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final Widget body;

  /// See [FloatingPillNav.action].
  final Widget? action;
  final bool showAction;

  /// Room to leave at the bottom of scrolling tab content. Inside the shell
  /// the bottom padding already includes the pill (Scaffold.extendBody).
  static double bottomSpace(BuildContext context) => MediaQuery.paddingOf(context).bottom + Space.lg;

  @override
  State<RunitNavScaffold> createState() => _RunitNavScaffoldState();
}

class _RunitNavScaffoldState extends State<RunitNavScaffold> {
  bool _hidden = false;

  @override
  void didUpdateWidget(RunitNavScaffold old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _hidden = false;
  }

  bool _onScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final hide = switch (n.direction) {
      ScrollDirection.reverse => n.metrics.extentAfter > 40,
      ScrollDirection.forward => false,
      ScrollDirection.idle => _hidden && n.metrics.extentAfter > 0,
    };
    if (hide != _hidden) setState(() => _hidden = hide);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: NotificationListener<UserScrollNotification>(onNotification: _onScroll, child: widget.body),
      bottomNavigationBar: FloatingPillNav(
        items: widget.items,
        index: widget.index,
        hidden: _hidden,
        onTap: widget.onTap,
        action: widget.action,
        showAction: widget.showAction,
      ),
    );
  }
}
