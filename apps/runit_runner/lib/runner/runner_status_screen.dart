import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

/// Pending / rejected / suspended. While pending, it listens to Supabase
/// Realtime, so the screen flips to the runner home the moment an admin
/// approves the application.
class RunnerStatusScreen extends ConsumerStatefulWidget {
  const RunnerStatusScreen({
    super.key,
    required this.runner,
    required this.onSignOut,
    required this.onReapply,
  });

  final RunnerProfile runner;
  final Future<void> Function() onSignOut;
  final VoidCallback onReapply;

  @override
  ConsumerState<RunnerStatusScreen> createState() => _RunnerStatusScreenState();
}

class _RunnerStatusScreenState extends ConsumerState<RunnerStatusScreen> {
  RealtimeChannel? _channel;
  RunitRepository? _repo;

  @override
  void initState() {
    super.initState();
    final uid = ref.read(currentUserIdProvider);
    if (uid == null) return;
    _repo = ref.read(runitRepositoryProvider);
    _channel = _repo!.watchRunnerProfile(uid, () {
      if (mounted) ref.invalidate(myRunnerProfileProvider);
    });
  }

  @override
  void dispose() {
    final channel = _channel;
    if (channel != null) _repo?.unsubscribe(channel);
    super.dispose();
  }

  Future<void> _checkAgain() async {
    ref.invalidate(myRunnerProfileProvider);
    await ref.read(myRunnerProfileProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final r = widget.runner;
    final campus = ref
        .watch(campusesProvider)
        .value
        ?.where((c) => c.id == r.campusId)
        .firstOrNull;
    const step = MotionTokens.stagger;

    final (IconData icon, Color color, String title, String body) = switch (r.status) {
      RunnerStatus.rejected => (
          Icons.edit_note_rounded,
          RunitColors.coral,
          'Not approved yet',
          r.rejectionReason?.isNotEmpty == true
              ? 'The reviewer said: “${r.rejectionReason}”. Update your details and send it again.'
              : 'Your application needs changes. Update your details and send it again.',
        ),
      RunnerStatus.suspended => (
          Icons.pause_circle_outline_rounded,
          RunitColors.amber,
          'Account paused',
          'Your runner account is paused. Contact the ${campus?.code ?? 'RunIt'} admin team to sort it out.',
        ),
      _ => (
          Icons.hourglass_top_rounded,
          RunitColors.mint,
          'Application received',
          'A ${campus?.code ?? 'campus'} admin is checking your details. This screen '
              'updates by itself the moment you’re approved.',
        ),
    };

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xxl, Space.gutter, Space.xxl),
          children: [
            Center(
              child: _OrbitBadge(
                icon: icon,
                color: color,
                spinning: r.status == RunnerStatus.pending,
              ),
            ),
            const SizedBox(height: Space.xl),
            FadeSlideIn(
              child: Text(title, style: text.displaySmall, textAlign: TextAlign.center),
            ),
            const SizedBox(height: Space.md),
            FadeSlideIn(
              delay: step,
              child: Text(
                body,
                style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant, height: 1.45),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: Space.xl),
            FadeSlideIn(
              delay: step * 2,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    children: [
                      _Detail('Campus', campus?.name ?? '—'),
                      _Detail('Delivers by', r.deliveryMethod.label),
                      _Detail('MoMo', _mask(r.momoNumber)),
                      if (r.studentId != null) _Detail('Student ID', r.studentId!),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: Space.xl),
            if (r.status == RunnerStatus.rejected)
              RunitButton(label: 'Update and re-apply', onPressed: widget.onReapply)
            else if (r.status == RunnerStatus.pending)
              RunitButton(
                label: 'Check again',
                variant: RunitButtonVariant.secondary,
                onPressed: _checkAgain,
              ),
            const SizedBox(height: Space.sm),
            RunitButton(
              label: 'Sign out',
              variant: RunitButtonVariant.ghost,
              onPressed: widget.onSignOut,
            ),
          ],
        ),
      ),
    );
  }

  static String _mask(String number) =>
      number.length <= 4 ? number : '•••• ${number.substring(number.length - 4)}';
}

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon in a soft disc with a dashed ring orbiting it while we wait.
class _OrbitBadge extends StatefulWidget {
  const _OrbitBadge({required this.icon, required this.color, required this.spinning});

  final IconData icon;
  final Color color;
  final bool spinning;

  @override
  State<_OrbitBadge> createState() => _OrbitBadgeState();
}

class _OrbitBadgeState extends State<_OrbitBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_OrbitBadge old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.spinning && Motion.of(context).decorative) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 150,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RotationTransition(
            turns: _spin,
            child: CustomPaint(
              size: const Size.square(150),
              painter: _DashedRingPainter(widget.color),
            ),
          ),
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color.withValues(alpha: 0.14),
            ),
            child: Icon(widget.icon, size: 46, color: widget.color),
          ),
        ],
      ),
    );
  }
}

class _DashedRingPainter extends CustomPainter {
  const _DashedRingPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 3;
    final paint = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const dashes = 18;
    const sweep = math.pi * 2 / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        i * sweep,
        sweep * 0.55,
        false,
        paint,
      );
    }
    // A brighter "satellite" dot riding the ring.
    canvas.drawCircle(center + Offset(radius, 0), 5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DashedRingPainter old) => old.color != color;
}
