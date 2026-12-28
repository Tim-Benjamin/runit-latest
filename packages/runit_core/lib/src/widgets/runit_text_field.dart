import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/motion.dart';
import '../theme/runit_colors.dart';
import '../theme/runit_tokens.dart';

/// Text field with RunIt's motion:
///
/// * focus → border thickens, a soft focus ring fades in, the icon pops;
/// * an error appears → the field shakes, turns coral and the message slides in;
/// * password fields get an eye toggle that flips between states.
///
/// Works inside a [Form]: `formKey.currentState!.validate()` runs [validator].
class RunitTextField extends StatefulWidget {
  const RunitTextField({
    super.key,
    required this.controller,
    required this.label,
    this.icon,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.obscure = false,
    this.onSubmitted,
    this.textCapitalization = TextCapitalization.none,
    this.maxLines = 1,
    this.minLines,
    this.inputFormatters,
    this.prefixText,
    this.helperText,
    this.hintText,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final IconData? icon;
  final String? Function(String value)? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final bool obscure;
  final ValueChanged<String>? onSubmitted;
  final TextCapitalization textCapitalization;
  final int maxLines;
  final int? minLines;
  final List<TextInputFormatter>? inputFormatters;
  final String? prefixText;
  final String? helperText;

  /// Placeholder shown inside the empty field once it's focused.
  final String? hintText;
  final ValueChanged<String>? onChanged;

  @override
  State<RunitTextField> createState() => _RunitTextFieldState();
}

class _RunitTextFieldState extends State<RunitTextField>
    with SingleTickerProviderStateMixin {
  final _focus = FocusNode();
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
  );
  late bool _hidden = widget.obscure;
  String? _shownError;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() => setState(() {});

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocus)
      ..dispose();
    _shake.dispose();
    super.dispose();
  }

  void _maybeShake(String? error) {
    if (error != null && error != _shownError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (RunitMotion.peekLevel(context) != MotionLevel.off) {
          _shake.forward(from: 0);
        }
        HapticFeedback.mediumImpact();
      });
    }
    _shownError = error;
  }

  @override
  Widget build(BuildContext context) {
    return FormField<String>(
      validator: widget.validator == null
          ? null
          : (_) => widget.validator!(widget.controller.text.trim()),
      builder: (field) {
        _maybeShake(field.errorText);
        return _buildField(context, field);
      },
    );
  }

  Widget _buildField(BuildContext context, FormFieldState<String> field) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final motion = Motion.of(context);
    final focused = _focus.hasFocus;
    final error = field.errorText;
    final duration = motion.essential(MotionTokens.standard);

    final borderColor = error != null
        ? RunitColors.coral
        : focused
            ? scheme.primary
            : scheme.outlineVariant;

    return AnimatedBuilder(
      animation: _shake,
      builder: (context, child) {
        final s = _shake.value;
        return Transform.translate(
          offset: Offset(math.sin(s * math.pi * 5) * 8 * (1 - s), 0),
          child: child,
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedContainer(
            duration: duration,
            curve: MotionTokens.standardCurve,
            padding: const EdgeInsets.only(left: Space.lg, right: Space.xs),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLowest,
              borderRadius: const BorderRadius.all(Radius.circular(18)),
              border: Border.all(
                color: borderColor,
                width: focused || error != null ? 2 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: (error != null ? RunitColors.coral : scheme.primary)
                      .withValues(alpha: focused ? 0.14 : 0),
                  spreadRadius: focused ? 4 : 0,
                ),
              ],
            ),
            child: Row(
              children: [
                if (widget.icon != null) ...[
                  AnimatedScale(
                    scale: focused ? 1.15 : 1,
                    duration: duration,
                    curve: Curves.easeOutBack,
                    child: Icon(
                      widget.icon,
                      size: 21,
                      color: error != null
                          ? RunitColors.coral
                          : focused
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: Space.md),
                ],
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _focus,
                    obscureText: _hidden,
                    keyboardType: widget.keyboardType,
                    textInputAction: widget.textInputAction,
                    autofillHints: widget.autofillHints,
                    textCapitalization: widget.textCapitalization,
                    maxLines: widget.obscure ? 1 : widget.maxLines,
                    minLines: widget.minLines,
                    inputFormatters: widget.inputFormatters,
                    autocorrect: !widget.obscure,
                    enableSuggestions: !widget.obscure,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    cursorColor: scheme.primary,
                    onChanged: (value) {
                      field.didChange(value);
                      if (field.hasError) field.validate();
                      widget.onChanged?.call(value);
                    },
                    onSubmitted: widget.onSubmitted,
                    decoration: InputDecoration(
                      labelText: widget.label,
                      hintText: widget.hintText,
                      hintMaxLines: 3,
                      prefixText: widget.prefixText,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(vertical: 18),
                      labelStyle: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      floatingLabelStyle: theme.textTheme.bodyMedium?.copyWith(
                        color: error != null ? RunitColors.coral : scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (widget.obscure)
                  IconButton(
                    tooltip: _hidden ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: AnimatedSwitcher(
                      duration: duration,
                      transitionBuilder: (child, animation) => RotationTransition(
                        turns: Tween<double>(begin: 0.6, end: 1).animate(animation),
                        child: ScaleTransition(scale: animation, child: child),
                      ),
                      child: Icon(
                        _hidden
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        key: ValueKey(_hidden),
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          AnimatedSize(
            duration: duration,
            curve: MotionTokens.standardCurve,
            alignment: Alignment.topLeft,
            child: error == null
                ? (widget.helperText == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(Space.lg, 6, Space.lg, 0),
                        child: Text(
                          widget.helperText!,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ))
                : Padding(
                    padding: const EdgeInsets.fromLTRB(Space.lg, 6, Space.lg, 0),
                    child: Text(
                      error,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: RunitColors.coral,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
