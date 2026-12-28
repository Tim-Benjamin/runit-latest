import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

/// After a delivery: 1–5 stars and an optional comment, once per order.
class RateRunnerCard extends ConsumerStatefulWidget {
  const RateRunnerCard({super.key, required this.order});

  final RunitOrder order;

  @override
  ConsumerState<RateRunnerCard> createState() => _RateRunnerCardState();
}

class _RateRunnerCardState extends ConsumerState<RateRunnerCard> {
  final _comment = TextEditingController();
  int _stars = 0;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    try {
      await ref.read(ordersRepositoryProvider).rate(widget.order.id, _stars, comment: _comment.text);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
      rethrow;
    }
    // Let the button's check mark play, then show the thank-you.
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) ref.invalidate(orderRatingProvider(widget.order.id));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.order.runnerId == null) return const SizedBox.shrink();
    final rating = ref.watch(orderRatingProvider(widget.order.id));
    // Quiet while loading or offline: rating is optional.
    if (!rating.hasValue) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final name = ref.watch(orderContactProvider(widget.order.id)).value?.firstName ?? 'your runner';
    final given = rating.value;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: AnimatedSize(
          duration: Motion.of(context).essential(MotionTokens.standard),
          curve: MotionTokens.emphasizedCurve,
          child: Column(
            children: [
              Text(
                given == null ? 'How was $name?' : 'Thanks for rating $name',
                style: text.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.sm),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: RatingStars(
                  value: given?.stars ?? _stars,
                  onChanged: given == null ? (v) => setState(() => _stars = v) : null,
                ),
              ),
              if (given == null && _stars == 0)
                Text('Tap a star', style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              if (given == null && _stars > 0) ...[
                const SizedBox(height: Space.md),
                RunitTextField(
                  controller: _comment,
                  label: 'Say more (optional)',
                  hintText: 'Only RunIt admins read this',
                  icon: Icons.chat_bubble_outline_rounded,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: [LengthLimitingTextInputFormatter(300)],
                ),
                const SizedBox(height: Space.md),
                RunitButton(label: 'Send rating', height: 48, onPressed: _send),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
