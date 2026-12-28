import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/engage.dart';
import '../data/providers.dart';
import '../motion/motion.dart';
import '../screens/status_viewer.dart';
import '../theme/runit_tokens.dart';
import 'fade_slide_in.dart';
import 'pressable_scale.dart';

/// Horizontal row of status rings. Hidden when there's nothing live.
class StatusRingsBar extends ConsumerStatefulWidget {
  const StatusRingsBar({super.key, this.padding = const EdgeInsets.symmetric(horizontal: Space.gutter)});

  final EdgeInsets padding;

  @override
  ConsumerState<StatusRingsBar> createState() => _StatusRingsBarState();
}

class _StatusRingsBarState extends ConsumerState<StatusRingsBar> {
  final _keys = <String, GlobalKey>{};

  Rect? _rectOf(List<StoryRing> rings, int i) {
    if (i < 0 || i >= rings.length) return null;
    final box = _keys[rings[i].title]?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final rings = ref.watch(storyFeedProvider).value ?? const <StoryRing>[];
    final text = Theme.of(context).textTheme;
    final duration = Motion.of(context).essential(MotionTokens.emphasized);

    return AnimatedSize(
      duration: duration,
      curve: MotionTokens.emphasizedCurve,
      alignment: Alignment.topCenter,
      child: rings.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: Space.lg),
              child: SizedBox(
                height: 98,
                child: ListView.separated(
                  padding: widget.padding,
                  scrollDirection: Axis.horizontal,
                  itemCount: rings.length,
                  separatorBuilder: (_, __) => const SizedBox(width: Space.md),
                  itemBuilder: (context, i) {
                    final ring = rings[i];
                    return FadeSlideIn(
                      delay: MotionTokens.stagger * i,
                      child: PressableScale(
                        child: GestureDetector(
                          onTap: () async {
                            await StatusViewer.open(context, rings, i, originOf: (r) => _rectOf(rings, r));
                            if (mounted) setState(() {}); // seen rings fade to grey
                          },
                          child: SizedBox(
                            width: 72,
                            child: Column(
                              children: [
                                StatusAvatar(key: _keys.putIfAbsent(ring.title, GlobalKey.new), ring: ring),
                                const SizedBox(height: 6),
                                Text(
                                  ring.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.labelMedium?.copyWith(
                                    fontWeight: ring.allSeen ? FontWeight.w500 : FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
    );
  }
}

Future<void> _openLink(String? url) async {
  if (url == null) return;
  final uri = Uri.tryParse(url);
  if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Banner announcements as a swipeable, auto-advancing carousel.
class AnnouncementBanners extends ConsumerStatefulWidget {
  const AnnouncementBanners({super.key, this.inset = Space.gutter});

  /// Side padding of each banner (0 inside an already padded list).
  final double inset;

  @override
  ConsumerState<AnnouncementBanners> createState() => _AnnouncementBannersState();
}

class _AnnouncementBannersState extends ConsumerState<AnnouncementBanners> {
  final _pages = PageController();
  Timer? _auto;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _auto = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!_pages.hasClients) return;
      final count = _visible().length;
      if (count < 2) return;
      _pages.animateToPage((_page + 1) % count, duration: const Duration(milliseconds: 500), curve: Curves.easeInOutCubic);
    });
  }

  @override
  void dispose() {
    _auto?.cancel();
    _pages.dispose();
    super.dispose();
  }

  List<Announcement> _visible() {
    final repo = ref.read(announcementsRepositoryProvider);
    return (ref.read(announcementsProvider).value ?? const [])
        .where((a) => !a.isPopup && !repo.hidden(a.id))
        .toList()
        .reversed
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(announcementsProvider);
    final items = _visible();
    final duration = Motion.of(context).essential(MotionTokens.emphasized);
    final tall = items.any((a) => a.imageUrl != null);

    return AnimatedSize(
      duration: duration,
      curve: MotionTokens.emphasizedCurve,
      alignment: Alignment.topCenter,
      child: items.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: Space.lg),
              child: Column(
                children: [
                  SizedBox(
                    height: tall ? 196 : 112,
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: items.length,
                      onPageChanged: (p) => setState(() => _page = p),
                      itemBuilder: (context, i) => AnimatedBuilder(
                        animation: _pages,
                        builder: (context, child) {
                          final page = _pages.hasClients && _pages.position.haveDimensions ? _pages.page! : 0.0;
                          final d = (page - i).abs().clamp(0.0, 1.0);
                          return Transform.scale(scale: 1 - d * 0.06, child: Opacity(opacity: 1 - d * 0.4, child: child));
                        },
                        child: _Banner(
                          a: items[i],
                          inset: widget.inset,
                          onClose: () async {
                            HapticFeedback.lightImpact().ignore();
                            await ref.read(announcementsRepositoryProvider).hide(items[i].id);
                            if (mounted) setState(() => _page = 0);
                          },
                        ),
                      ),
                    ),
                  ),
                  if (items.length > 1) ...[
                    const SizedBox(height: Space.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < items.length; i++)
                          AnimatedContainer(
                            duration: Motion.of(context).essential(MotionTokens.standard),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _page ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: i == _page ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.a, required this.onClose, required this.inset});

  final Announcement a;
  final VoidCallback onClose;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset == 0 ? 2 : inset),
      child: PressableScale(
        pressedScale: 0.98,
        child: Material(
          color: a.color,
          borderRadius: Corners.card,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: a.ctaUrl == null ? null : () => _openLink(a.ctaUrl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (a.imageUrl != null)
                  SizedBox(
                    height: 84,
                    child: Image.network(a.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.xs, Space.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(a.icon, color: Colors.white, size: 22),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                              if (a.body != null)
                                Text(a.body!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.88))),
                              if (a.ctaLabel != null) ...[
                                const Spacer(),
                                Text('${a.ctaLabel} →',
                                    style: text.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: onClose,
                          icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                          tooltip: 'Hide',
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

/// Shows each popup announcement once, with a springy entrance.
class AnnouncementPopupHost extends ConsumerStatefulWidget {
  const AnnouncementPopupHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AnnouncementPopupHost> createState() => _AnnouncementPopupHostState();
}

class _AnnouncementPopupHostState extends ConsumerState<AnnouncementPopupHost> {
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(announcementsProvider, (_, next) => _maybeShow(next.value), fireImmediately: true);
  }

  Future<void> _maybeShow(List<Announcement>? list) async {
    if (_showing || list == null) return;
    final repo = ref.read(announcementsRepositoryProvider);
    final next = list.reversed.where((a) => a.isPopup && !repo.popupSeen(a.id)).firstOrNull;
    if (next == null) return;
    _showing = true;
    await repo.markPopupSeen(next.id);
    await Future<void>.delayed(const Duration(milliseconds: 700)); // let the screen settle
    if (!mounted) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black54,
      transitionDuration: Motion.of(context).essential(const Duration(milliseconds: 420)),
      pageBuilder: (_, __, ___) => _Popup(a: next),
      transitionBuilder: (_, anim, __, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack), child: child),
      ),
    );
    _showing = false;
    if (mounted) unawaited(_maybeShow(ref.read(announcementsProvider).value));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Popup extends StatelessWidget {
  const _Popup({required this.a});

  final Announcement a;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Material(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (a.imageUrl != null)
                  AspectRatio(
                    aspectRatio: 16 / 10,
                    child: Image.network(a.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: a.color)),
                  )
                else
                  Container(
                    height: 110,
                    color: a.color,
                    alignment: Alignment.center,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: Motion.of(context).essential(const Duration(milliseconds: 900)),
                      curve: Curves.elasticOut,
                      builder: (_, t, child) => Transform.scale(scale: t, child: child),
                      child: Icon(a.icon, color: Colors.white, size: 48),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(Space.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.title, style: text.headlineSmall),
                      if (a.body != null) ...[
                        const SizedBox(height: Space.sm),
                        Text(a.body!, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                      ],
                      const SizedBox(height: Space.xl),
                      Row(
                        children: [
                          if (a.ctaUrl != null)
                            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Later')),
                          const Spacer(),
                          FilledButton(
                            onPressed: () {
                              Navigator.of(context).pop();
                              _openLink(a.ctaUrl);
                            },
                            child: Text(a.ctaLabel ?? 'Got it'),
                          ),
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
    );
  }
}
