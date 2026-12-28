import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';

/// Six boxes for an email code.
///
/// * the active box glows; digits pop in with a spring;
/// * paste or the keyboard's one-time-code suggestion fills every box at once;
/// * [onCompleted] fires when all digits are in;
/// * call `key.currentState!.reject()` on a wrong code: the row shakes,
///   flashes coral and clears; `accept()` turns the boxes mint in a wave.
class OtpInput extends StatefulWidget {
  const OtpInput({super.key, this.length = 6, required this.onCompleted, this.onChanged});

  final int length;
  final ValueChanged<String> onCompleted;
  final ValueChanged<String>? onChanged;

  @override
  OtpInputState createState() => OtpInputState();
}

class OtpInputState extends State<OtpInput> with TickerProviderStateMixin {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  bool _error = false;

  String get code => _controller.text;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _shake.dispose();
    _wave.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    final clipped = digits.length > widget.length ? digits.substring(0, widget.length) : digits;
    if (clipped != value) {
      _controller.value = TextEditingValue(
        text: clipped,
        selection: TextSelection.collapsed(offset: clipped.length),
      );
    }
    if (_error) setState(() => _error = false);
    HapticFeedback.selectionClick();
    widget.onChanged?.call(clipped);
    setState(() {});
    if (clipped.length == widget.length) widget.onCompleted(clipped);
  }

  /// Wrong code: shake, flash coral, clear.
  void reject() {
    HapticFeedback.heavyImpact();
    setState(() => _error = true);
    if (RunitMotion.peekLevel(context) != MotionLevel.off) _shake.forward(from: 0);
    Future<void>.delayed(const Duration(milliseconds: 650), () {
      if (!mounted) return;
      _controller.clear();
      setState(() => _error = false);
      _focus.requestFocus();
    });
  }

  /// Right code: mint wave across the boxes.
  void accept() {
    if (RunitMotion.peekLevel(context) == MotionLevel.off) {
      _wave.value = 1;
    } else {
      _wave.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final motion = Motion.of(context);
    final value = _controller.text;
    final duration = motion.essential(MotionTokens.standard);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _focus.requestFocus(),
      child: Stack(
        children: [
          // The real input, invisible: handles keyboard, paste and autofill.
          Opacity(
            opacity: 0,
            child: SizedBox(
              height: 1,
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: _onChanged,
                showCursor: false,
                enableInteractiveSelection: false,
              ),
            ),
          ),
          AnimatedBuilder(
            animation: Listenable.merge([_shake, _wave]),
            builder: (context, _) {
              final s = _shake.value;
              return Transform.translate(
                offset: Offset(math.sin(s * math.pi * 6) * 10 * (1 - s), 0),
                child: Row(
                  children: [
                    for (var i = 0; i < widget.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: _box(i, value, scheme, text, duration)),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _box(int i, String value, ColorScheme scheme, TextTheme text, Duration duration) {
    final filled = i < value.length;
    final active = _focus.hasFocus && i == value.length.clamp(0, widget.length - 1);

    // Wave: each box turns mint slightly after the previous one.
    final start = i / (widget.length + 2);
    final w = ((_wave.value - start) * 3).clamp(0.0, 1.0);

    final border = _error
        ? RunitColors.coral
        : w > 0
            ? RunitColors.mint
            : active
                ? scheme.primary
                : filled
                    ? scheme.outline
                    : scheme.outlineVariant;

    return Transform.translate(
      offset: Offset(0, -6 * math.sin(w * math.pi)),
      child: AnimatedContainer(
        duration: duration,
        curve: MotionTokens.standardCurve,
        height: 60,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: w > 0
              ? Color.alphaBlend(
                  RunitColors.mint.withValues(alpha: 0.18 * w),
                  scheme.surfaceContainerLowest,
                )
              : scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border, width: active || _error || w > 0 ? 2 : 1.2),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: active ? 0.14 : 0),
              spreadRadius: active ? 4 : 0,
            ),
          ],
        ),
        child: AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOutBack,
          transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
          child: filled
              ? Text(
                  value[i],
                  key: ValueKey('d$i${value[i]}'),
                  style: text.headlineSmall?.copyWith(
                    color: _error ? RunitColors.coral : scheme.onSurface,
                  ),
                )
              : active
                  ? _Caret(key: const ValueKey('caret'), color: scheme.primary)
                  : const SizedBox.shrink(key: ValueKey('empty')),
        ),
      ),
    );
  }
}

/// Blinking caret for the active box.
class _Caret extends StatefulWidget {
  const _Caret({super.key, required this.color});

  final Color color;

  @override
  State<_Caret> createState() => _CaretState();
}

class _CaretState extends State<_Caret> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _blink,
      child: Container(width: 2, height: 24, color: widget.color),
    );
  }
}
