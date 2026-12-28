import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../data/engage.dart';
import '../data/providers.dart';
import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../widgets/particle_burst.dart';

String compactCount(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1).replaceAll('.0', '')}M';
  if (n >= 10000) return '${(n / 1000).toStringAsFixed(n >= 100000 ? 0 : 1).replaceAll('.0', '')}K';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1).replaceAll('.0', '')}K';
  return '$n';
}

/// A number that rolls up (or down) when it changes.
class RollingCount extends StatelessWidget {
  const RollingCount({super.key, required this.value, this.style});

  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context).essential(const Duration(milliseconds: 380));
    return ClipRect(
      child: AnimatedSwitcher(
        duration: duration,
        transitionBuilder: (child, a) {
          final incoming = child.key == ValueKey(value);
          return SlideTransition(
            position: Tween(begin: Offset(0, incoming ? 0.8 : -0.8), end: Offset.zero)
                .animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)),
            child: FadeTransition(opacity: a, child: child),
          );
        },
        child: Text(
          compactCount(value),
          key: ValueKey(value),
          style: (style ?? const TextStyle()).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    );
  }
}

/// Full-screen status viewer: rings flip like a cube, slides tap through,
/// hold to pause, double-tap to like, swipe down to close.
class StatusViewer extends ConsumerStatefulWidget {
  const StatusViewer({super.key, required this.rings, required this.initialRing, this.current});

  final List<StoryRing> rings;
  final int initialRing;

  /// Which ring is on screen (for the closing animation).
  final ValueNotifier<int>? current;

  /// [originOf] gives the on-screen rect of ring i, so the viewer grows out
  /// of the ring you tapped and shrinks back into the ring you're on when it
  /// closes.
  static Future<void> open(
    BuildContext context,
    List<StoryRing> rings,
    int index, {
    Rect? Function(int ring)? originOf,
  }) {
    HapticFeedback.selectionClick();
    final current = ValueNotifier<int>(index);
    final size = MediaQuery.sizeOf(context);
    final fallback = Rect.fromCenter(center: Offset(size.width / 2, size.height / 3), width: 64, height: 64);
    final motion = Motion.of(context);
    return Navigator.of(context, rootNavigator: true)
        .push(PageRouteBuilder<void>(
          opaque: false,
          transitionDuration: motion.essential(const Duration(milliseconds: 480)),
          reverseTransitionDuration: motion.essential(const Duration(milliseconds: 420)),
          pageBuilder: (_, __, ___) => StatusViewer(rings: rings, initialRing: index, current: current),
          transitionsBuilder: (context, a, __, child) {
            if (motion.isOff) return child;
            if (!motion.isFull) return FadeTransition(opacity: a, child: child);
            return AnimatedBuilder(
              animation: a,
              child: child,
              builder: (context, child) {
                final origin = originOf?.call(current.value) ?? fallback;
                final curved = (a.status == AnimationStatus.reverse ? Curves.easeInCubic : Curves.easeOutCubic).transform(a.value);
                return Stack(
                  children: [
                    // Home dims behind the growing circle.
                    Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: 0.55 * curved))),
                    ClipPath(
                      clipper: _CircleReveal(origin, curved),
                      child: Transform.scale(scale: 0.92 + 0.08 * curved, child: child),
                    ),
                  ],
                );
              },
            );
          },
        ))
        .whenComplete(current.dispose);
  }

  @override
  ConsumerState<StatusViewer> createState() => _StatusViewerState();
}

class _StatusViewerState extends ConsumerState<StatusViewer> {
  late final PageController _pages = PageController(initialPage: widget.initialRing)
    ..addListener(() {
      final p = _pages.page?.round();
      if (p != null && widget.current != null && widget.current!.value != p) widget.current!.value = p;
    });
  double _drag = 0;
  bool _closing = false;

  // No full-screen mode switch: toggling the system bars made Home jump
  // ("shake") when the viewer closed. Light status-bar icons instead.

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    HapticFeedback.lightImpact();
    Navigator.of(context).maybePop();
  }

  void _nextRing() {
    final page = _pages.page?.round() ?? 0;
    if (page >= widget.rings.length - 1) {
      _close();
    } else {
      _pages.nextPage(duration: Motion.of(context).essential(const Duration(milliseconds: 420)), curve: Curves.easeInOutCubic);
    }
  }

  void _prevRing() {
    final page = _pages.page?.round() ?? 0;
    if (page > 0) {
      _pages.previousPage(duration: Motion.of(context).essential(const Duration(milliseconds: 420)), curve: Curves.easeInOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cube = Motion.of(context).isFull;
    final progress = (_drag / 400).clamp(0.0, 1.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: GestureDetector(
      onVerticalDragUpdate: (d) => setState(() => _drag = math.max(0, _drag + d.delta.dy)),
      onVerticalDragEnd: (d) {
        if (_drag > 120 || (d.primaryVelocity ?? 0) > 900) {
          _close();
        } else {
          setState(() => _drag = 0);
        }
      },
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 1 - progress * 0.7),
        child: Transform.translate(
          offset: Offset(0, _drag),
          child: Transform.scale(
            scale: 1 - progress * 0.15,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(progress * 32),
              child: PageView.builder(
                controller: _pages,
                itemCount: widget.rings.length,
                itemBuilder: (context, i) {
                  final player = _RingPlayer(
                    key: ValueKey(widget.rings[i].title),
                    ring: widget.rings[i],
                    paused: _drag > 0,
                    onDone: _nextRing,
                    onBeforeFirst: _prevRing,
                    pages: _pages,
                    index: i,
                  );
                  if (!cube) return player;
                  // 3D cube between rings.
                  return AnimatedBuilder(
                    animation: _pages,
                    builder: (context, child) {
                      final page = _pages.hasClients && _pages.position.haveDimensions ? _pages.page! : widget.initialRing.toDouble();
                      final delta = (i - page).clamp(-1.0, 1.0);
                      return Transform(
                        alignment: delta > 0 ? Alignment.centerLeft : Alignment.centerRight,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0012)
                          ..rotateY(delta * math.pi / 2.4),
                        child: child,
                      );
                    },
                    child: player,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _RingPlayer extends ConsumerStatefulWidget {
  const _RingPlayer({
    super.key,
    required this.ring,
    required this.paused,
    required this.onDone,
    required this.onBeforeFirst,
    required this.pages,
    required this.index,
  });

  final StoryRing ring;
  final bool paused;
  final VoidCallback onDone;
  final VoidCallback onBeforeFirst;
  final PageController pages;
  final int index;

  @override
  ConsumerState<_RingPlayer> createState() => _RingPlayerState();
}

class _RingPlayerState extends ConsumerState<_RingPlayer> with SingleTickerProviderStateMixin {
  late int _i = widget.ring.startIndex;
  late final AnimationController _progress = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
  VideoPlayerController? _video;
  bool _ready = false;
  bool _holding = false;
  bool _failed = false;
  Offset? _heartAt;
  int _heartKey = 0;
  final _viewed = <String>{};

  Story get _story => widget.ring.stories[_i];

  @override
  void initState() {
    super.initState();
    widget.pages.addListener(_onPageScroll);
    _load();
  }

  @override
  void didUpdateWidget(_RingPlayer old) {
    super.didUpdateWidget(old);
    if (old.paused != widget.paused) _syncPlaying();
  }

  @override
  void dispose() {
    widget.pages.removeListener(_onPageScroll);
    _progress.dispose();
    _video?.dispose();
    super.dispose();
  }

  void _onPageScroll() => _syncPlaying();

  bool get _shouldPlay {
    final page = widget.pages.hasClients && widget.pages.position.haveDimensions ? widget.pages.page! : widget.index.toDouble();
    return _ready && !_holding && !widget.paused && (page - widget.index).abs() < 0.01;
  }

  void _syncPlaying() {
    if (!mounted) return;
    if (_shouldPlay) {
      if (!_progress.isAnimating && _progress.value < 1) _progress.forward();
      _video?.play();
      _markViewed();
    } else {
      _progress.stop();
      _video?.pause();
    }
  }

  Future<void> _load() async {
    _progress.stop();
    _progress.value = 0;
    final old = _video;
    _video = null;
    old?.dispose().ignore();
    setState(() {
      _ready = false;
      _failed = false;
    });
    final s = _story;
    switch (s.kind) {
      case StoryKind.text:
        _progress.duration = Duration(seconds: s.seconds);
        _ready = true;
      case StoryKind.image:
        _progress.duration = Duration(seconds: s.seconds);
        // Becomes ready when the image's first frame paints (see build).
        final imageUrl = s.mediaUrl;
        if (imageUrl != null) {
          final image = NetworkImage(imageUrl);
          final stream = image.resolve(const ImageConfiguration());
          late final ImageStreamListener l;
          l = ImageStreamListener((_, __) {
            stream.removeListener(l);
            if (mounted && _story.id == s.id) setState(() => _ready = true);
            _syncPlaying();
          }, onError: (_, __) {
            stream.removeListener(l);
            if (mounted && _story.id == s.id) setState(() => _failed = _ready = true);
            _syncPlaying();
          });
          stream.addListener(l);
        }
      case StoryKind.video:
        final videoUrl = s.mediaUrl;
        if (videoUrl == null) break;
        final v = VideoPlayerController.networkUrl(Uri.parse(videoUrl));
        _video = v;
        try {
          await v.initialize();
          if (!mounted || _video != v) return;
          final d = v.value.duration;
          _progress.duration = d > Duration.zero ? (d > const Duration(seconds: 60) ? const Duration(seconds: 60) : d) : const Duration(seconds: 15);
          _ready = true;
        } catch (_) {
          if (!mounted) return;
          _progress.duration = const Duration(seconds: 4);
          _failed = _ready = true;
        }
    }
    if (mounted) setState(() {});
    _syncPlaying();
  }

  void _markViewed() {
    final s = _story;
    if (_viewed.contains(s.id)) return;
    _viewed.add(s.id);
    s.seen = true;
    ref.read(storiesRepositoryProvider).view(s.id).then((v) {
      if (mounted) setState(() => s.views = v);
    }).catchError((Object _) {});
  }

  void _next() {
    if (_i < widget.ring.stories.length - 1) {
      setState(() => _i++);
      _load();
    } else {
      widget.onDone();
    }
  }

  void _prev() {
    if (_i > 0) {
      setState(() => _i--);
      _load();
    } else {
      widget.onBeforeFirst();
      _progress.value = 0;
      _syncPlaying();
    }
  }

  Future<void> _like({Offset? at}) async {
    final s = _story;
    HapticFeedback.mediumImpact().ignore();
    if (at != null) {
      setState(() {
        _heartAt = at;
        _heartKey++;
      });
      if (s.liked) return; // double-tap only ever likes
    }
    final wasLiked = s.liked;
    setState(() {
      s.liked = !wasLiked;
      s.likes += wasLiked ? -1 : 1;
    });
    if (!wasLiked && mounted) {
      final box = context.findRenderObject() as RenderBox?;
      final origin = at != null ? box?.localToGlobal(at) : null;
      if (origin != null) {
        ParticleBurst.show(context, origin, count: 18, power: 1.1, colors: const [Color(0xFFFF4D6D), Color(0xFFFF8FA3), RunitColors.amber]);
      }
    }
    try {
      final (liked, likes) = await ref.read(storiesRepositoryProvider).toggleLike(s.id);
      if (mounted) {
        setState(() {
          s.liked = liked;
          s.likes = likes;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          s.liked = wasLiked;
          s.likes += wasLiked ? 1 : -1;
        });
      }
    }
  }

  Future<void> _openCta() async {
    final url = _story.ctaUrl;
    if (url == null) return;
    _holding = true;
    _syncPlaying();
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    _holding = false;
    _syncPlaying();
  }

  @override
  Widget build(BuildContext context) {
    final s = _story;
    final text = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final chrome = Motion.of(context).essential(const Duration(milliseconds: 200));

    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => d.localPosition.dx < box.maxWidth / 3 ? _prev() : _next(),
        onDoubleTapDown: (d) => _like(at: d.localPosition),
        onDoubleTap: () {},
        onLongPressStart: (_) {
          setState(() => _holding = true);
          _syncPlaying();
        },
        onLongPressEnd: (_) {
          setState(() => _holding = false);
          _syncPlaying();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // ── The slide ──
            AnimatedSwitcher(
              duration: Motion.of(context).essential(const Duration(milliseconds: 260)),
              child: KeyedSubtree(key: ValueKey(s.id), child: _content(s, text)),
            ),

            // Loading shimmer until media is ready.
            if (!_ready)
              const Center(child: SizedBox.square(dimension: 36, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))),

            // Shade top and bottom so white UI stays readable.
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x66000000), Color(0x00000000), Color(0x00000000), Color(0x99000000)],
                    stops: [0, 0.18, 0.62, 1],
                  ),
                ),
              ),
            ),

            // ── Bars + header ──
            AnimatedOpacity(
              opacity: _holding ? 0 : 1,
              duration: chrome,
              child: Padding(
                padding: EdgeInsets.fromLTRB(10, top + 8, 10, 0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (var j = 0; j < widget.ring.stories.length; j++)
                          Expanded(
                            child: Container(
                              height: 3,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(3)),
                              alignment: Alignment.centerLeft,
                              child: j < _i
                                  ? const FractionallySizedBox(widthFactor: 1, heightFactor: 1, child: _Bar())
                                  : j == _i
                                      ? AnimatedBuilder(
                                          animation: _progress,
                                          builder: (_, __) => FractionallySizedBox(widthFactor: _progress.value, heightFactor: 1, child: const _Bar()),
                                        )
                                      : null,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        StatusAvatar(ring: widget.ring, size: 38),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.ring.title,
                                  style: text.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                              Text(_ago(s.createdAt), style: text.labelSmall?.copyWith(color: Colors.white70)),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.close_rounded, color: Colors.white),
                          tooltip: 'Close',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // ── Caption, button, views and likes ──
            Positioned(
              left: 16,
              right: 16,
              bottom: bottom + 18,
              child: AnimatedOpacity(
                opacity: _holding ? 0 : 1,
                duration: chrome,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (s.caption != null && s.kind != StoryKind.text)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(s.caption!,
                            style: text.bodyLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w600, height: 1.35)),
                      ),
                    Row(
                      children: [
                        if (s.ctaLabel != null && s.ctaUrl != null)
                          _CtaButton(label: s.ctaLabel!, onTap: _openCta),
                        const Spacer(),
                        const Icon(Icons.visibility_outlined, color: Colors.white, size: 20),
                        const SizedBox(width: 5),
                        RollingCount(value: s.views, style: text.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 16),
                        _LikeButton(liked: s.liked, onTap: () => _like()),
                        const SizedBox(width: 5),
                        RollingCount(value: s.likes, style: text.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // ── Big heart where you double-tapped ──
            if (_heartAt != null)
              Positioned(
                left: _heartAt!.dx - 60,
                top: _heartAt!.dy - 60,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_heartKey),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 900),
                    onEnd: () {
                      if (mounted) setState(() => _heartAt = null);
                    },
                    builder: (_, t, __) {
                      final pop = t < 0.35 ? Curves.easeOutBack.transform(t / 0.35) * 1.15 : 1.15 - (t - 0.35) * 0.3;
                      return Opacity(
                        opacity: t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3,
                        child: Transform.translate(
                          offset: Offset(0, t > 0.6 ? -(t - 0.6) * 120 : 0),
                          child: Transform.rotate(
                            angle: -0.2 + 0.2 * t,
                            child: Transform.scale(
                              scale: pop,
                              child: const Icon(Icons.favorite_rounded, size: 120, color: Color(0xFFFF4D6D),
                                  shadows: [Shadow(color: Color(0x66000000), blurRadius: 24)]),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(Story s, TextTheme text) {
    if (_failed) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: Icon(Icons.broken_image_outlined, color: Colors.white38, size: 48)),
      );
    }
    switch (s.kind) {
      case StoryKind.text:
        final style = switch (s.font) {
          'body' => text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          'mono' => text.headlineSmall?.copyWith(fontFamily: 'monospace', fontWeight: FontWeight.w600),
          _ => text.displaySmall?.copyWith(fontWeight: FontWeight.w800),
        };
        return ColoredBox(
          color: s.bg,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Motion.of(context).essential(const Duration(milliseconds: 600)),
                curve: Curves.easeOutBack,
                builder: (_, t, child) => Opacity(opacity: t.clamp(0.0, 1.0), child: Transform.scale(scale: 0.85 + 0.15 * t, child: child)),
                child: Text(s.body ?? '', textAlign: TextAlign.center, style: style?.copyWith(color: s.fg, height: 1.2)),
              ),
            ),
          ),
        );
      case StoryKind.image:
        return ColoredBox(
          color: Colors.black,
          child: Image.network(
            s.mediaUrl ?? '',
            fit: BoxFit.cover,
            frameBuilder: (_, child, frame, sync) => AnimatedOpacity(
              opacity: frame == null && !sync ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              child: child,
            ),
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        );
      case StoryKind.video:
        final v = _video;
        if (v == null || !v.value.isInitialized) {
          return s.thumbUrl == null
              ? const ColoredBox(color: Colors.black)
              : Image.network(s.thumbUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink());
        }
        return ColoredBox(
          color: Colors.black,
          child: FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v)),
          ),
        );
    }
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }
}

class _Bar extends StatelessWidget {
  const _Bar();

  @override
  Widget build(BuildContext context) =>
      DecoratedBox(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(3)));
}

class _CtaButton extends StatelessWidget {
  const _CtaButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.of(context).essential(const Duration(milliseconds: 500)),
      curve: Curves.easeOutBack,
      builder: (_, t, child) => Transform.scale(scale: 0.7 + 0.3 * t, child: Opacity(opacity: t.clamp(0.0, 1.0), child: child)),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: const TextStyle(color: RunitColors.cyprusInk, fontWeight: FontWeight.w800)),
                const SizedBox(width: 6),
                const Icon(Icons.arrow_forward_rounded, size: 18, color: RunitColors.cyprusInk),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LikeButton extends StatelessWidget {
  const _LikeButton({required this.liked, required this.onTap});

  final bool liked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(liked),
        tween: Tween(begin: liked ? 0.4 : 1, end: 1),
        duration: Motion.of(context).essential(const Duration(milliseconds: 650)),
        curve: Curves.elasticOut,
        builder: (_, s, child) => Transform.scale(scale: s, child: child),
        child: Icon(
          liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          color: liked ? const Color(0xFFFF4D6D) : Colors.white,
          size: 26,
        ),
      ),
    );
  }
}

/// Round status thumbnail with an animated gradient ring while unseen.
class StatusAvatar extends StatefulWidget {
  const StatusAvatar({super.key, required this.ring, this.size = 68});

  final StoryRing ring;
  final double size;

  @override
  State<StatusAvatar> createState() => _StatusAvatarState();
}

class _StatusAvatarState extends State<StatusAvatar> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  /// 0 = colourful (new slides), 1 = grey (all seen). Animates when a ring
  /// is finished, with a little pop.
  late final AnimationController _seen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    value: widget.ring.allSeen ? 1 : 0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(StatusAvatar old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final seen = widget.ring.allSeen;
    if (seen && _seen.value < 1 && !_seen.isAnimating) {
      // Let the closing animation land first.
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted) _seen.duration = Motion.of(context).essential(const Duration(milliseconds: 700));
        if (mounted) _seen.forward();
      });
    } else if (!seen && _seen.value > 0) {
      _seen.value = 0;
    }
    if (!seen && Motion.of(context).decorative) {
      if (!_spin.isAnimating) _spin.repeat();
    } else if (seen) {
      // Keep spinning until the grey has faded in.
      Future<void>.delayed(const Duration(milliseconds: 950), () {
        if (mounted && widget.ring.allSeen) _spin.stop();
      });
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _seen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cover = widget.ring.cover;
    final thumb = cover.thumbUrl ?? (cover.kind == StoryKind.image ? cover.mediaUrl : null);
    final scheme = Theme.of(context).colorScheme;
    final s = widget.size;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_spin, _seen]),
        builder: (_, inner) {
          final g = _seen.value;
          final pop = 1 + math.sin(g * math.pi) * 0.08;
          return Transform.scale(
            scale: pop,
            child: SizedBox.square(
              dimension: s,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Grey ring underneath, colourful ring fading out over it.
                  Container(decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.outlineVariant)),
                  if (g < 1)
                    Opacity(
                      opacity: 1 - g,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: SweepGradient(
                            transform: GradientRotation(_spin.value * 2 * math.pi),
                            colors: const [RunitColors.mint, RunitColors.amber, Color(0xFFFF4D6D), RunitColors.mint],
                          ),
                        ),
                      ),
                    ),
                  Container(
                    width: s - 6 + 2 * g,
                    height: s - 6 + 2 * g,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.surface),
                  ),
                  inner!,
                ],
              ),
            ),
          );
        },
        child: ClipOval(
          child: SizedBox.square(
            dimension: s - 10,
            child: thumb != null
                ? Image.network(thumb, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: cover.bg))
                : ColoredBox(
                    color: cover.bg,
                    child: Center(
                      child: Text(
                        (cover.body ?? widget.ring.title).trim().characters.take(2).toString(),
                        style: TextStyle(color: cover.fg, fontWeight: FontWeight.w800, fontSize: s * 0.26),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Circle that grows from [origin] to cover the whole screen.
class _CircleReveal extends CustomClipper<Path> {
  _CircleReveal(this.origin, this.t);

  final Rect origin;
  final double t;

  @override
  Path getClip(Size size) {
    final c = origin.center;
    final far = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((p) => (p - c).distance).reduce(math.max);
    final r = origin.shortestSide / 2 + (far - origin.shortestSide / 2) * t;
    return Path()..addOval(Rect.fromCircle(center: c, radius: r));
  }

  @override
  bool shouldReclip(_CircleReveal old) => old.t != t || old.origin != origin;
}
