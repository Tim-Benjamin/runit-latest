import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:runit_core/runit_core.dart';

/// Renders a [CategoryForm]'s questions. Text answers are validated by the
/// surrounding [Form]; everything else always holds a valid value.
class CategoryFields extends StatefulWidget {
  const CategoryFields({
    super.key,
    required this.form,
    required this.values,
    required this.onChanged,
  });

  final CategoryForm form;
  final Map<String, Object?> values;
  final void Function(String key, Object? value) onChanged;

  @override
  State<CategoryFields> createState() => _CategoryFieldsState();
}

class _CategoryFieldsState extends State<CategoryFields> {
  final _controllers = <String, TextEditingController>{};

  TextEditingController _controller(DetailField f) => _controllers.putIfAbsent(f.key, () {
        final c = TextEditingController(text: widget.values[f.key]?.toString() ?? '');
        c.addListener(() => widget.onChanged(f.key, c.text));
        return c;
      });

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.form.fields;
    final children = <Widget>[];

    // Pair up short neighbours (Pages + Copies, name + phone) on one row.
    for (var i = 0; i < fields.length; i++) {
      final f = fields[i];
      final next = i + 1 < fields.length ? fields[i + 1] : null;
      final pairNumbers = f.kind == DetailKind.number && next?.kind == DetailKind.number;
      if (pairNumbers) {
        children.add(Row(
          children: [
            Expanded(child: _field(f)),
            const SizedBox(width: Space.md),
            Expanded(child: _field(next!)),
          ],
        ));
        i++;
      } else {
        children.add(_field(f));
      }
      children.add(const SizedBox(height: Space.md));
    }
    if (children.isNotEmpty) children.removeLast();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget _field(DetailField f) {
    final value = widget.values[f.key];
    switch (f.kind) {
      case DetailKind.text:
      case DetailKind.multiline:
      case DetailKind.phone:
        final multiline = f.kind == DetailKind.multiline;
        return RunitTextField(
          controller: _controller(f),
          label: f.required ? f.label : '${f.label} (optional)',
          hintText: f.hint,
          helperText: f.helper,
          icon: f.icon,
          maxLines: multiline ? 5 : 1,
          minLines: multiline ? 2 : null,
          keyboardType: switch (f.kind) {
            DetailKind.phone => TextInputType.phone,
            DetailKind.multiline => TextInputType.multiline,
            _ => TextInputType.text,
          },
          inputFormatters: f.kind == DetailKind.phone
              ? [FilteringTextInputFormatter.allow(RegExp(r'[\d +]')), LengthLimitingTextInputFormatter(16)]
              : null,
          textCapitalization: f.kind == DetailKind.phone ? TextCapitalization.none : TextCapitalization.sentences,
          validator: (v) => f.validate(v),
        );
      case DetailKind.number:
        return _Stepper(
          field: f,
          value: (value as num?)?.toInt() ?? f.min,
          onChanged: (v) => widget.onChanged(f.key, v),
        );
      case DetailKind.choice:
        return _ChoicePills(
          field: f,
          value: value as String?,
          onChanged: (v) => widget.onChanged(f.key, v),
        );
      case DetailKind.toggle:
        return _ToggleRow(
          field: f,
          value: value == true,
          onChanged: (v) => widget.onChanged(f.key, v),
        );
    }
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: Space.xs),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

/// − 12 +, with a rolling number. Hold a button to go faster.
class _Stepper extends StatefulWidget {
  const _Stepper({required this.field, required this.value, required this.onChanged});

  final DetailField field;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_Stepper> createState() => _StepperState();
}

class _StepperState extends State<_Stepper> {
  Timer? _repeat;
  int _direction = 1;
  late int _value = widget.value;

  @override
  void didUpdateWidget(_Stepper old) {
    super.didUpdateWidget(old);
    if (_repeat == null) _value = widget.value;
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  void _bump(int by) {
    final next = (_value + by).clamp(widget.field.min, widget.field.max);
    if (next == _value) {
      HapticFeedback.heavyImpact();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _direction = by.sign;
      _value = next;
    });
    widget.onChanged(next);
  }

  void _startRepeat(int by) {
    _repeat?.cancel();
    var ticks = 0;
    _repeat = Timer.periodic(const Duration(milliseconds: 90), (_) {
      ticks++;
      _bump(ticks > 15 ? by * 10 : by);
    });
  }

  void _stopRepeat() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final duration = Motion.of(context).essential(MotionTokens.quick);

    Widget button(IconData icon, int by) => GestureDetector(
          onLongPressStart: (_) => _startRepeat(by),
          onLongPressEnd: (_) => _stopRepeat(),
          onLongPressCancel: _stopRepeat,
          child: BouncyIconButton(
            icon: icon,
            size: 40,
            background: scheme.surfaceContainerHigh,
            tooltip: by > 0 ? 'More' : 'Fewer',
            onPressed: () => _bump(by),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(widget.field.label),
        Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: const BorderRadius.all(Radius.circular(18)),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            children: [
              button(Icons.remove_rounded, -1),
              Expanded(
                child: ClipRect(
                  child: AnimatedSwitcher(
                    duration: duration,
                    transitionBuilder: (child, a) {
                      final incoming = child.key == ValueKey(_value);
                      final from = Offset(0, (incoming ? 0.6 : -0.6) * _direction);
                      return SlideTransition(
                        position: Tween(begin: from, end: Offset.zero).animate(a),
                        child: FadeTransition(opacity: a, child: child),
                      );
                    },
                    child: Text(
                      '$_value',
                      key: ValueKey(_value),
                      textAlign: TextAlign.center,
                      style: text.titleLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                ),
              ),
              button(Icons.add_rounded, 1),
            ],
          ),
        ),
      ],
    );
  }
}

/// A row of pills; the highlight slides to the chosen one.
class _ChoicePills extends StatelessWidget {
  const _ChoicePills({required this.field, required this.value, required this.onChanged});

  final DetailField field;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final options = field.options;
    final selected = options.indexWhere((o) => o.value == value);
    final duration = Motion.of(context).essential(MotionTokens.standard);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(field.label),
        Container(
          height: 50,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: Corners.pill,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth / options.length;
              return Stack(
                children: [
                  if (selected >= 0)
                    AnimatedPositioned(
                      duration: duration,
                      curve: MotionTokens.emphasizedCurve,
                      left: w * selected,
                      top: 0,
                      bottom: 0,
                      width: w,
                      child: Container(
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: Corners.pill,
                          boxShadow: [
                            BoxShadow(color: scheme.primary.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 3)),
                          ],
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      for (final (i, o) in options.indexed)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              onChanged(o.value);
                            },
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: duration,
                                style: (text.labelLarge ?? const TextStyle()).copyWith(
                                  color: i == selected ? scheme.onPrimary : scheme.onSurface,
                                  fontWeight: FontWeight.w700,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (o.icon != null && options.length <= 3) ...[
                                      Icon(o.icon, size: 16, color: i == selected ? scheme.onPrimary : scheme.primary),
                                      const SizedBox(width: 4),
                                    ],
                                    Flexible(child: Text(o.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                                  ],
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
        ),
        if (field.helper != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, top: Space.xs),
            child: Text(field.helper!, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
      ],
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({required this.field, required this.value, required this.onChanged});

  final DetailField field;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final duration = Motion.of(context).essential(MotionTokens.standard);
    return PressableScale(
      pressedScale: 0.98,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onChanged(!value);
        },
        child: AnimatedContainer(
          duration: duration,
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          decoration: BoxDecoration(
            color: value ? scheme.primaryContainer : scheme.surfaceContainerLowest,
            borderRadius: const BorderRadius.all(Radius.circular(18)),
            border: Border.all(color: value ? scheme.primary.withValues(alpha: 0.5) : scheme.outlineVariant),
          ),
          child: Row(
            children: [
              if (field.icon != null) ...[
                AnimatedRotation(
                  turns: value ? 0 : -0.05,
                  duration: duration,
                  child: Icon(field.icon, color: value ? scheme.primary : scheme.onSurfaceVariant),
                ),
                const SizedBox(width: Space.md),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(field.label, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    if (field.helper != null)
                      Text(field.helper!, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}
