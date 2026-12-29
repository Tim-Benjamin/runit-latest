import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

import 'category_fields.dart';
import 'map_picker_screen.dart';

/// One scrolling page: category → its own questions → route (A → B) →
/// budget → price → place.
class NewOrderScreen extends ConsumerStatefulWidget {
  const NewOrderScreen({
    super.key,
    required this.initialCategory,
    required this.onPickLocation,
    required this.onPlaced,
    required this.onBack,
  });

  final OrderCategory initialCategory;

  /// Opens the map picker; returns the chosen spot (or null if cancelled).
  final Future<PickedLocation?> Function(MapPickRequest request) onPickLocation;
  final void Function(RunitOrder order) onPlaced;
  final VoidCallback onBack;

  @override
  ConsumerState<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends ConsumerState<NewOrderScreen> {
  final _form = GlobalKey<FormState>();
  final _pickupName = TextEditingController();
  final _dropLabel = TextEditingController();
  final _dropNote = TextEditingController();
  final _budget = TextEditingController(text: '0');

  late OrderCategory _category = widget.initialCategory;

  /// Answers per category, so switching back and forth keeps what was typed.
  final _answers = <OrderCategory, Map<String, Object?>>{};

  PickedLocation? _drop;
  PickedLocation? _pickup;
  bool _pickupMissing = false;
  OrderQuote? _quote;
  Object? _quoteError;
  bool _quoting = false;
  Timer? _quoteDebounce;

  CategoryForm get _spec => _category.form;
  Map<String, Object?> get _values => _answers.putIfAbsent(_category, _spec.initialValues);

  @override
  void initState() {
    super.initState();
    _budget.addListener(() => setState(() {}));
    unawaited(_initDropoff());
  }

  @override
  void dispose() {
    _quoteDebounce?.cancel();
    for (final c in [_pickupName, _dropLabel, _dropNote, _budget]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _budgetValue => _category.buysItems ? (double.tryParse(_budget.text.trim()) ?? 0) : 0;

  Future<void> _initDropoff() async {
    // Start where the customer is; fall back to the campus centre.
    LatLngRecord? here = await DeviceLocation.lastKnown();
    try {
      here = await DeviceLocation.current();
    } catch (_) {}
    if (here == null) {
      final campus = await ref.read(myCampusProvider.future);
      if (campus != null) here = (lat: campus.centerLat, lng: campus.centerLng);
    }
    if (!mounted || here == null || _drop != null) return;
    final spot = here;
    setState(() => _drop = PickedLocation(lat: spot.lat, lng: spot.lng, nearby: 'Your current location'));
    _requote();
    // Put a name on it in the background.
    final label = await ref.read(placesRepositoryProvider).labelFor(spot.lat, spot.lng);
    if (!mounted || label == null || _drop?.lat != spot.lat) return;
    setState(() => _drop = PickedLocation(lat: spot.lat, lng: spot.lng, nearby: label));
  }

  void _requote() {
    _quoteDebounce?.cancel();
    final drop = _drop;
    if (drop == null) return;
    setState(() => _quoting = true);
    _quoteDebounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final q = await ref.read(ordersRepositoryProvider).quote(
              dropoffLat: drop.lat,
              dropoffLng: drop.lng,
              pickupLat: _pickup?.lat,
              pickupLng: _pickup?.lng,
            );
        if (!mounted) return;
        setState(() {
          _quote = q;
          _quoteError = null;
          _quoting = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _quote = null;
          _quoteError = e;
          _quoting = false;
        });
      }
    });
  }

  Future<void> _pick({required bool pickup}) async {
    HapticFeedback.selectionClick().ignore();
    final start = (pickup ? _pickup : _drop) ?? _drop;
    final campus = ref.read(myCampusProvider).value;
    final result = await widget.onPickLocation(MapPickRequest(
      title: pickup ? 'Search pickup place' : 'Search delivery place',
      lat: start?.lat ?? campus?.centerLat ?? 5.1158,
      lng: start?.lng ?? campus?.centerLng ?? -1.2908,
      confirmLabel: pickup ? 'Pick up from here' : 'Deliver here',
      pinLetter: pickup ? 'A' : 'B',
    ));
    if (result == null || !mounted) return;
    setState(() {
      if (pickup) {
        _pickup = result;
        _pickupMissing = false;
        if (_pickupName.text.trim().isEmpty && result.label != null) _pickupName.text = result.label!;
      } else {
        _drop = result;
        if (_dropLabel.text.trim().isEmpty && result.label != null) _dropLabel.text = result.label!;
        if (_dropNote.text.trim().isEmpty && result.note != null) _dropNote.text = result.note!;
      }
    });
    _requote();
  }

  void _setCategory(OrderCategory c) {
    if (c == _category) return;
    setState(() {
      _category = c;
      _pickupMissing = false;
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _place() async {
    FocusScope.of(context).unfocus();
    final formOk = _form.currentState?.validate() ?? false;
    final drop = _drop;
    final quote = _quote;
    final spec = _spec;

    if (drop == null || quote == null) {
      _snack(_quoteError != null ? friendlyError(_quoteError!) : 'Pick a delivery spot first');
      throw const AuthValidationFailed();
    }
    if (spec.pickupRequired && _pickup == null) {
      setState(() => _pickupMissing = true);
      _snack('Pin where the runner should collect it (A)');
      throw const AuthValidationFailed();
    }
    for (final f in spec.fields) {
      final problem = f.validate(_values[f.key]);
      if (problem != null && f.kind != DetailKind.text && f.kind != DetailKind.multiline && f.kind != DetailKind.phone) {
        _snack('${f.label}: $problem');
        throw const AuthValidationFailed();
      }
    }
    if (!formOk) throw const AuthValidationFailed();

    final details = spec.clean(_values);
    final pickupName = _pickupName.text.trim();
    try {
      final order = await ref.read(ordersRepositoryProvider).create(
            category: _category,
            description: spec.summary(details, pickupName.isEmpty ? null : pickupName),
            details: details,
            dropoffLabel: _dropLabel.text.trim(),
            dropoffNote: _dropNote.text.trim(),
            dropoffLat: drop.lat,
            dropoffLng: drop.lng,
            itemBudget: _budgetValue,
            pickupName: pickupName,
            pickupLat: _pickup?.lat,
            pickupLng: _pickup?.lng,
          );
      Future<void>.delayed(const Duration(milliseconds: 950), () {
        if (mounted) widget.onPlaced(order);
      });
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
    final motion = Motion.of(context);
    const step = MotionTokens.stagger;
    final quote = _quote;
    final cap = quote?.itemCap;
    final spec = _spec;
    final swap = motion.essential(MotionTokens.standard);

    Widget section(int i, String title, Widget child, {String? trailing}) => FadeSlideIn(
          delay: step * i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: Space.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, style: text.titleMedium)),
                    if (trailing != null)
                      Text(trailing, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
                const SizedBox(height: Space.md),
                child,
              ],
            ),
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, Space.xxl),
            children: [
              Row(
                children: [
                  BouncyIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    background: scheme.surfaceContainerHigh,
                    onPressed: widget.onBack,
                  ),
                ],
              ),
              const SizedBox(height: Space.lg),

              // ── Title: the category's drawing flies in from Home ──
              Row(
                children: [
                  Hero(
                    tag: 'category-${widget.initialCategory.name}',
                    child: AnimatedSwitcher(
                      duration: swap,
                      transitionBuilder: (child, a) => ScaleTransition(
                        scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                        child: child,
                      ),
                      child: CategoryArt(key: ValueKey(_category), category: _category, size: 68),
                    ),
                  ),
                  const SizedBox(width: Space.lg),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: swap,
                      layoutBuilder: (current, previous) =>
                          Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                      child: Text(_titleFor(_category),
                          key: ValueKey(_category), style: text.headlineMedium),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xl),

              // ── Category ──
              section(
                1,
                'Category',
                _CategoryPicker(selected: _category, onChanged: _setCategory),
              ),

              // ── This category's questions ──
              FadeSlideIn(
                delay: step * 2,
                child: AnimatedSize(
                  duration: motion.essential(MotionTokens.emphasized),
                  curve: MotionTokens.emphasizedCurve,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: motion.essential(MotionTokens.emphasized),
                    switchInCurve: MotionTokens.emphasizedCurve,
                    switchOutCurve: Curves.easeIn,
                    layoutBuilder: (current, previous) =>
                        Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0.08, 0), end: Offset.zero).animate(a),
                        child: child,
                      ),
                    ),
                    child: Padding(
                      key: ValueKey(_category),
                      padding: const EdgeInsets.only(bottom: Space.xl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Details', style: text.titleMedium),
                          const SizedBox(height: Space.md),
                          if (spec.notice != null) ...[
                            _Notice(text: spec.notice!),
                            const SizedBox(height: Space.md),
                          ],
                          CategoryFields(
                            form: spec,
                            values: _values,
                            onChanged: (key, value) => setState(() => _values[key] = value),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // ── Route: A → B ──
              section(
                3,
                'Route',
                _RouteCard(
                  pickupTitle: spec.pickupTitle,
                  pickupRequired: spec.pickupRequired,
                  pickupMissing: _pickupMissing,
                  pickup: _pickup,
                  drop: _drop,
                  pickupName: RunitTextField(
                    controller: _pickupName,
                    label: spec.pickupNameLabel,
                    hintText: spec.pickupNameHint,
                    icon: Icons.storefront_outlined,
                    textCapitalization: TextCapitalization.words,
                    validator: spec.pickupRequired
                        ? (v) => v.length < 2 ? 'Where should the runner collect it?' : null
                        : null,
                  ),
                  dropFields: Column(
                    children: [
                      RunitTextField(
                        controller: _dropLabel,
                        label: 'Hall / hostel and room',
                        hintText: 'e.g. Valco Hall, Block B, Rm 214',
                        icon: Icons.apartment_rounded,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) => v.length < 2 ? 'Where exactly should they bring it?' : null,
                      ),
                      const SizedBox(height: Space.sm),
                      RunitTextField(
                        controller: _dropNote,
                        label: 'Note for the runner (optional)',
                        hintText: 'e.g. Call when you’re at the gate',
                        icon: Icons.sticky_note_2_outlined,
                        textCapitalization: TextCapitalization.sentences,
                      ),
                    ],
                  ),
                  onPickPickup: () => _pick(pickup: true),
                  onClearPickup: _pickup == null || spec.pickupRequired
                      ? null
                      : () {
                          setState(() => _pickup = null);
                          _requote();
                        },
                  onPickDrop: () => _pick(pickup: false),
                ),
              ),

              // ── Budget (not for Pickup & drop) ──
              AnimatedSize(
                duration: motion.essential(MotionTokens.standard),
                curve: MotionTokens.standardCurve,
                alignment: Alignment.topCenter,
                child: !_category.buysItems
                    ? const SizedBox(width: double.infinity)
                    : section(
                        4,
                        'Item budget',
                        RunitTextField(
                          controller: _budget,
                          label: spec.budgetLabel,
                          icon: Icons.payments_outlined,
                          prefixText: 'GH₵ ',
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,4}(\.\d{0,2})?'))],
                          helperText: cap == null
                              ? 'The runner pays first; you repay in cash on delivery.'
                              : 'Your limit is ${ghs(cap)}. It grows as you complete orders.',
                          validator: (v) {
                            final value = double.tryParse(v) ?? 0;
                            if (cap != null && value > cap) return 'Above your limit of ${ghs(cap)}';
                            return null;
                          },
                        ),
                        trailing: 'Use 0 if nothing to buy',
                      ),
              ),

              // ── Price ──
              FadeSlideIn(
                delay: step * 5,
                child: _PriceCard(
                  quote: quote,
                  error: _quoteError,
                  loading: _quoting,
                  budget: _budgetValue,
                  buysItems: _category.buysItems,
                ),
              ),
              const SizedBox(height: Space.xl),
              FadeSlideIn(
                delay: step * 6,
                child: RunitButton(
                  label: quote == null ? 'Place order' : 'Place order · ${ghs(quote.suggestedFee + _budgetValue)}',
                  icon: const Icon(Icons.bolt_rounded),
                  onPressed: _place,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _titleFor(OrderCategory c) => switch (c) {
        OrderCategory.food => 'Get food',
        OrderCategory.groceries => 'Shop for me',
        OrderCategory.gas => 'Refill my gas',
        OrderCategory.parcel => 'Pickup & drop',
        OrderCategory.shop => 'Shop order',
      };
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: RunitColors.amber.withValues(alpha: 0.14),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 20, color: RunitColors.amber),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurface)),
          ),
        ],
      ),
    );
  }
}

/// Two by two, so every name fits in full: frosted glass over soft patches
/// of each category's colour. The chosen one glows.
class _CategoryPicker extends StatelessWidget {
  const _CategoryPicker({required this.selected, required this.onChanged});

  final OrderCategory selected;
  final ValueChanged<OrderCategory> onChanged;

  static Color _glow(OrderCategory c) => switch (c) {
        OrderCategory.food => const Color(0xFFF68B3D),
        OrderCategory.groceries => const Color(0xFFF2C233),
        OrderCategory.gas => const Color(0xFFE2452F),
        _ => const Color(0xFF6C8CFF),
      };

  @override
  Widget build(BuildContext context) {
    const all = OrderCategory.requestable;
    final height = 52 + 24 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return BackdropGroup(
      child: SizedBox(
        height: height * 2 + Space.sm,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (i, c) in all.indexed)
              Align(
                alignment: Alignment(i.isEven ? -1 : 0.3, i < 2 ? -0.9 : 0.9),
                child: Glow(
                  color: _glow(c).withValues(alpha: c == selected ? 0.85 : 0.38),
                  size: c == selected ? height * 1.25 : height * 0.95,
                ),
              ),
            Column(
              children: [
                for (var i = 0; i < all.length; i += 2) ...[
                  if (i > 0) const SizedBox(height: Space.sm),
                  Expanded(
                    child: Row(
                      // The glass fills the row's height, not just its content's.
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final c in all.skip(i).take(2)) ...[
                          if (c != all[i]) const SizedBox(width: Space.sm),
                          Expanded(
                            child: _CategoryChip(category: c, selected: c == selected, onTap: () => onChanged(c)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.category, required this.selected, required this.onTap});

  final OrderCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      child: PressableScale(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Glass(
            borderRadius: Corners.card,
            outline: selected ? scheme.primary : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  // Hops when chosen.
                  TweenAnimationBuilder<double>(
                    key: ValueKey(selected),
                    tween: Tween(begin: selected ? 0.7 : 1, end: 1),
                    duration: Motion.of(context).essential(const Duration(milliseconds: 520)),
                    curve: Curves.elasticOut,
                    builder: (_, s, child) =>
                        Transform.scale(scale: s, alignment: Alignment.bottomCenter, child: child),
                    child: CategoryArt(category: category, size: 50),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      category.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(
                        height: 1.2,
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pickup (A) and drop-off (B) joined by a dotted line, each with its map
/// pin and its own text fields.
class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.pickupTitle,
    required this.pickupRequired,
    required this.pickupMissing,
    required this.pickup,
    required this.drop,
    required this.pickupName,
    required this.dropFields,
    required this.onPickPickup,
    required this.onClearPickup,
    required this.onPickDrop,
  });

  final String pickupTitle;
  final bool pickupRequired;
  final bool pickupMissing;
  final PickedLocation? pickup;
  final PickedLocation? drop;
  final Widget pickupName;
  final Widget dropFields;
  final VoidCallback onPickPickup;
  final VoidCallback? onClearPickup;
  final VoidCallback onPickDrop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = pickup, d = drop;

    Widget stop({required String letter, required Color color, required String title, required Widget child, bool last = false}) =>
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 32,
                child: Column(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                      child: Text(letter,
                          style: text.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                    ),
                    if (!last) const Expanded(child: _DottedLine()),
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: last ? 0 : Space.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: Space.sm),
                        child: Text(title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      child,
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: Corners.card,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          stop(
            letter: 'A',
            color: RunitColors.amber,
            title: pickupRequired ? pickupTitle : '$pickupTitle (optional)',
            child: Column(
              children: [
                pickupName,
                const SizedBox(height: Space.sm),
                _LocationTile(
                  icon: Icons.add_location_alt_outlined,
                  title: p == null
                      ? (pickupRequired ? 'Pin the pickup spot' : 'Pin the pickup spot (optional)')
                      : p.display,
                  subtitle: p == null
                      ? (pickupRequired ? 'Required for Pickup & drop' : 'Gives a more accurate price')
                      : 'Tap to move the pin',
                  done: p != null,
                  error: pickupMissing,
                  onTap: onPickPickup,
                  onClear: onClearPickup,
                ),
              ],
            ),
          ),
          stop(
            letter: 'B',
            color: RunitColors.cyprus,
            title: 'Deliver to',
            last: true,
            child: Column(
              children: [
                _LocationTile(
                  icon: Icons.my_location_rounded,
                  title: d == null ? 'Finding your location…' : d.display,
                  subtitle: d == null ? 'Or tap to search the map' : 'Tap to search or move the pin',
                  done: d != null,
                  onTap: onPickDrop,
                ),
                const SizedBox(height: Space.sm),
                dropFields,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DottedLine extends StatelessWidget {
  const _DottedLine();

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _DotsPainter(Theme.of(context).colorScheme.outline),
        child: const SizedBox(width: 2),
      );
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var y = 6.0; y < size.height - 2; y += 9) {
      canvas.drawCircle(Offset(size.width / 2, y), 1.6, paint);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}

class _LocationTile extends StatelessWidget {
  const _LocationTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.done,
    required this.onTap,
    this.onClear,
    this.error = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final bool error;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final border = error
        ? RunitColors.coral
        : done
            ? scheme.primary.withValues(alpha: 0.5)
            : scheme.outlineVariant;
    return PressableScale(
      pressedScale: 0.98,
      child: AnimatedContainer(
        duration: Motion.of(context).essential(MotionTokens.standard),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(18)),
          border: Border.all(color: border, width: error ? 2 : 1),
        ),
        child: Material(
          color: scheme.surfaceContainerLowest,
          borderRadius: const BorderRadius.all(Radius.circular(17)),
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(17)),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Row(
                children: [
                  Icon(done ? Icons.check_circle_rounded : icon,
                      color: error ? RunitColors.coral : (done ? RunitColors.mint : scheme.onSurfaceVariant)),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        Text(subtitle, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  if (onClear != null)
                    IconButton(onPressed: onClear, icon: const Icon(Icons.close_rounded), tooltip: 'Remove pin')
                  else
                    Icon(Icons.travel_explore_rounded, color: scheme.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fee + items = what you'll pay. Numbers roll when they change.
class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.quote,
    required this.error,
    required this.loading,
    required this.budget,
    required this.buysItems,
  });

  final OrderQuote? quote;
  final Object? error;
  final bool loading;
  final double budget;
  final bool buysItems;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final q = quote;

    if (error != null && q == null) {
      return Container(
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: RunitColors.coral.withValues(alpha: 0.1),
          borderRadius: Corners.card,
        ),
        child: Row(
          children: [
            const Icon(Icons.wrong_location_outlined, color: RunitColors.coral),
            const SizedBox(width: Space.md),
            Expanded(child: Text(friendlyError(error!), style: text.bodyMedium)),
          ],
        ),
      );
    }

    return AnimatedOpacity(
      opacity: loading ? 0.55 : 1,
      duration: Motion.of(context).essential(MotionTokens.quick),
      child: Container(
        padding: const EdgeInsets.all(Space.xl),
        decoration: const BoxDecoration(color: RunitColors.cyprus, borderRadius: Corners.card),
        child: Column(
          children: [
            _line(context, 'Delivery fee', q?.suggestedFee ?? 0,
                note: q == null ? null : (q.distanceM > 0 ? distanceLabel(q.distanceM) : 'base fare')),
            if (buysItems) ...[
              const SizedBox(height: Space.sm),
              _line(context, 'Items (up to)', budget),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Divider(color: RunitColors.sand.withValues(alpha: 0.2)),
            ),
            _line(context, 'You pay in cash', (q?.suggestedFee ?? 0) + budget, big: true),
            if (q != null && !q.isOpen) ...[
              const SizedBox(height: Space.md),
              Text(
                'RunIt ${q.campusCode} is closed now. Orders open ${q.opensAt} – ${q.closesAt}.',
                style: text.bodySmall?.copyWith(color: RunitColors.amber),
              ),
            ],
            if (q != null && q.isOpen) ...[
              const SizedBox(height: Space.sm),
              Text(
                'Runners may counter-offer a higher fee. You choose whether to accept.',
                style: text.bodySmall?.copyWith(color: RunitColors.sand.withValues(alpha: 0.6)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, String label, double value, {String? note, bool big = false}) {
    final text = Theme.of(context).textTheme;
    final duration = Motion.of(context).essential(const Duration(milliseconds: 600));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              text: label,
              children: [
                if (note != null)
                  TextSpan(
                    text: '  $note',
                    style: TextStyle(color: RunitColors.sand.withValues(alpha: 0.55), fontSize: 12),
                  ),
              ],
            ),
            style: (big ? text.titleMedium : text.bodyMedium)?.copyWith(color: RunitColors.sand),
          ),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(end: value),
          duration: duration,
          curve: MotionTokens.emphasizedCurve,
          builder: (context, v, _) => Text(
            ghs(v),
            style: (big ? text.headlineSmall : text.titleMedium)?.copyWith(
              color: big ? RunitColors.mint : RunitColors.sand,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
