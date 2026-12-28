import 'package:flutter/material.dart';

import 'order_models.dart';

// ════════════════════════════════════════════════════════════════════════════
// Per-category order forms.
//
// Each category describes its own questions here. The customer app renders
// them as a form; the runner app shows the answers back as a checklist.
// Answers are stored in orders.details (jsonb) and a readable one-line
// summary goes into orders.description.
// ════════════════════════════════════════════════════════════════════════════

enum DetailKind { text, multiline, number, choice, toggle, phone }

@immutable
class DetailOption {
  const DetailOption(this.value, this.label, {this.icon});

  final String value;
  final String label;
  final IconData? icon;
}

@immutable
class DetailField {
  const DetailField({
    required this.key,
    required this.label,
    required this.kind,
    this.icon,
    this.hint,
    this.helper,
    this.required = false,
    this.options = const [],
    this.initial,
    this.min = 1,
    this.max = 999,
    this.onLabel,
  });

  final String key;
  final String label;
  final DetailKind kind;
  final IconData? icon;
  final String? hint;
  final String? helper;
  final bool required;

  /// For [DetailKind.choice].
  final List<DetailOption> options;

  /// Starting value (String, int or bool depending on [kind]).
  final Object? initial;

  /// Range for [DetailKind.number].
  final int min;
  final int max;

  /// How a `true` toggle reads to the runner, e.g. "Fragile — handle with care".
  final String? onLabel;

  /// Readable value for the runner, or null to leave the row out.
  String? display(Object? value) {
    switch (kind) {
      case DetailKind.toggle:
        return value == true ? (onLabel ?? 'Yes') : null;
      case DetailKind.choice:
        final match = options.where((o) => o.value == value).firstOrNull;
        return match?.label;
      case DetailKind.number:
        return value is num ? '${value.toInt()}' : null;
      case DetailKind.text:
      case DetailKind.multiline:
      case DetailKind.phone:
        final s = value?.toString().trim() ?? '';
        return s.isEmpty ? null : s;
    }
  }

  /// Error message, or null when the value is acceptable.
  String? validate(Object? value) {
    switch (kind) {
      case DetailKind.text:
      case DetailKind.multiline:
        final s = value?.toString().trim() ?? '';
        if (required && s.length < 2) return 'Please fill this in';
        return null;
      case DetailKind.phone:
        final digits = (value?.toString() ?? '').replaceAll(RegExp(r'\D'), '');
        if (digits.isEmpty) return required ? 'Add a phone number' : null;
        if (!RegExp(r'^(0\d{9}|233\d{9})$').hasMatch(digits)) return 'Use a number like 024 123 4567';
        return null;
      case DetailKind.number:
        if (value is! num) return required ? 'Add a number' : null;
        if (value < min || value > max) return 'Between $min and $max';
        return null;
      case DetailKind.choice:
        if (required && options.every((o) => o.value != value)) return 'Pick one';
        return null;
      case DetailKind.toggle:
        return null;
    }
  }
}

/// Everything the order form needs to know about one category.
@immutable
class CategoryForm {
  const CategoryForm({
    required this.fields,
    required this.summary,
    required this.pickupTitle,
    required this.pickupNameLabel,
    this.pickupNameHint,
    this.pickupRequired = false,
    this.budgetLabel = 'Max the runner should spend',
    this.notice,
  });

  final List<DetailField> fields;

  /// Builds orders.description from the answers (and the pickup name).
  final String Function(Map<String, Object?> v, String? pickupName) summary;

  /// "Pick up from", "Collect from", "Print at", …
  final String pickupTitle;
  final String pickupNameLabel;
  final String? pickupNameHint;

  /// Pickup & drop needs a real pickup point.
  final bool pickupRequired;
  final String budgetLabel;

  /// A short heads-up shown above the fields (rules, safety).
  final String? notice;

  Map<String, Object?> initialValues() => {
        for (final f in fields)
          if (f.initial != null) f.key: f.initial,
      };

  /// Only the answers this form knows about, trimmed, empties dropped.
  Map<String, Object?> clean(Map<String, Object?> values) {
    final out = <String, Object?>{};
    for (final f in fields) {
      final v = values[f.key];
      if (v == null) continue;
      if (v is String) {
        final s = v.trim();
        if (s.isNotEmpty) out[f.key] = s;
      } else {
        out[f.key] = v;
      }
    }
    return out;
  }

  /// Readable rows for the runner: (label, value).
  List<(String, String)> describe(Map<String, dynamic> details) => [
        for (final f in fields)
          if (f.display(details[f.key]) case final shown?) (f.label, shown),
      ];
}

String _join(Iterable<String?> parts, [String sep = ', ']) =>
    parts.where((p) => p != null && p.trim().isNotEmpty).map((p) => p!.trim()).join(sep);

String _opt(DetailField f, Object? v) => f.display(v) ?? '';

String _limit(String s) {
  final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (one.length <= 600) return one.length < 3 ? '$one order' : one;
  return '${one.substring(0, 597)}…';
}

// ── Field library ─────────────────────────────────────────────────────────
const _foodItems = DetailField(
  key: 'items',
  label: 'Your order',
  kind: DetailKind.multiline,
  icon: Icons.restaurant_menu_rounded,
  hint: 'e.g. 2 packs of jollof with chicken, 1 Fanta',
  required: true,
);
const _foodExtras = DetailField(
  key: 'extras',
  label: 'Extras or preferences',
  kind: DetailKind.text,
  icon: Icons.local_dining_rounded,
  hint: 'e.g. extra shito, no pepper',
);
const _foodCutlery = DetailField(
  key: 'cutlery',
  label: 'Cutlery',
  kind: DetailKind.toggle,
  icon: Icons.flatware_rounded,
  helper: 'Ask for a spoon or fork',
  onLabel: 'Add cutlery',
  initial: false,
);


const _groceryShop = DetailField(
  key: 'budget_note',
  label: 'Brand or price preferences',
  kind: DetailKind.text,
  icon: Icons.sell_outlined,
  hint: 'e.g. Only Frytol oil, cheapest bread is fine',
);
const _groceryList = DetailField(
  key: 'list',
  label: 'Shopping list',
  kind: DetailKind.multiline,
  icon: Icons.checklist_rounded,
  hint: 'One item per line\n1 sugar bread\n2 Milo sachets',
  required: true,
);
const _grocerySwap = DetailField(
  key: 'substitutes',
  label: 'Allow swaps',
  kind: DetailKind.toggle,
  icon: Icons.swap_horiz_rounded,
  helper: 'Runner may buy a similar item if one is out',
  onLabel: 'Similar items are OK',
  initial: true,
);

const _gasSize = DetailField(
  key: 'size',
  label: 'Cylinder size',
  kind: DetailKind.choice,
  required: true,
  initial: '6kg',
  options: [
    DetailOption('3kg', '3 kg'),
    DetailOption('6kg', '6 kg'),
    DetailOption('12.5kg', '12.5 kg'),
    DetailOption('14.5kg', '14.5 kg'),
  ],
);
const _gasFill = DetailField(
  key: 'fill',
  label: 'How much',
  kind: DetailKind.choice,
  required: true,
  initial: 'full',
  options: [
    DetailOption('full', 'Fill it up'),
    DetailOption('amount', 'Up to my budget'),
  ],
);
const _gasHandover = DetailField(
  key: 'handover',
  label: 'Cylinder handover',
  kind: DetailKind.text,
  icon: Icons.handshake_outlined,
  hint: 'e.g. I’ll bring it down to the porter’s lodge',
);


const _parcelWhat = DetailField(
  key: 'what',
  label: 'What’s being moved',
  kind: DetailKind.text,
  icon: Icons.inventory_2_outlined,
  hint: 'e.g. Laptop charger in a black pouch',
  required: true,
);
const _parcelSize = DetailField(
  key: 'size',
  label: 'Size',
  kind: DetailKind.choice,
  required: true,
  initial: 'small',
  options: [
    DetailOption('small', 'Small', icon: Icons.shopping_bag_outlined),
    DetailOption('medium', 'Medium', icon: Icons.inventory_2_outlined),
    DetailOption('large', 'Large', icon: Icons.luggage_outlined),
  ],
  helper: 'Small fits in a bag · Medium is a box · Large needs two hands',
);
const _parcelFragile = DetailField(
  key: 'fragile',
  label: 'Fragile',
  kind: DetailKind.toggle,
  icon: Icons.wine_bar_outlined,
  helper: 'Glass, electronics, food in bowls…',
  onLabel: 'Fragile — handle with care',
  initial: false,
);
const _parcelSenderName = DetailField(
  key: 'sender_name',
  label: 'Who hands it over',
  kind: DetailKind.text,
  icon: Icons.person_outline_rounded,
  hint: 'Leave empty if it’s you',
);
const _parcelSenderPhone = DetailField(
  key: 'sender_phone',
  label: 'Their phone',
  kind: DetailKind.phone,
  icon: Icons.call_outlined,
);
const _parcelRecipientName = DetailField(
  key: 'recipient_name',
  label: 'Who receives it',
  kind: DetailKind.text,
  icon: Icons.person_pin_circle_outlined,
  hint: 'Leave empty if it’s you',
);
const _parcelRecipientPhone = DetailField(
  key: 'recipient_phone',
  label: 'Their phone',
  kind: DetailKind.phone,
  icon: Icons.call_outlined,
);

// ── Forms ───────────────────────────────────────────────────────────────────
extension OrderCategoryForm on OrderCategory {
  CategoryForm get form => switch (this) {
        OrderCategory.food => CategoryForm(
            fields: const [_foodItems, _foodExtras, _foodCutlery],
            pickupTitle: 'Buy from',
            pickupNameLabel: 'Restaurant or joint',
            pickupNameHint: 'e.g. Auntie Esi’s, Science Market',
            summary: (v, from) => _limit(_join([
              v['items']?.toString(),
              if (from != null && from.isNotEmpty) 'from $from',
              v['extras']?.toString(),
              if (v['cutlery'] == true) 'with cutlery',
            ], ' · ')),
          ),
        OrderCategory.groceries => CategoryForm(
            fields: const [_groceryList, _groceryShop, _grocerySwap],
            pickupTitle: 'Shop at',
            pickupNameLabel: 'Shop or market (optional)',
            pickupNameHint: 'e.g. Melcom, Science Market, Kotokuraba',
            summary: (v, from) => _limit(_join([
              (v['list']?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).join(', '),
              if (from != null && from.isNotEmpty) 'from $from',
              v['budget_note']?.toString(),
              if (v['substitutes'] == true) 'swaps OK',
            ], ' · ')),
          ),
        OrderCategory.gas => CategoryForm(
            fields: const [_gasSize, _gasFill, _gasHandover],
            pickupTitle: 'Refill at',
            pickupNameLabel: 'Filling station (optional)',
            pickupNameHint: 'Leave empty to let the runner choose',
            budgetLabel: 'Max for the refill',
            notice: 'The runner collects your empty cylinder first, refills it, then brings it back.',
            summary: (v, from) => _limit(_join([
              'Refill ${_opt(_gasSize, v['size'])} gas cylinder',
              _opt(_gasFill, v['fill']).toLowerCase(),
              if (from != null && from.isNotEmpty) 'at $from',
              v['handover']?.toString(),
            ], ' · ')),
          ),
        OrderCategory.parcel => CategoryForm(
            fields: const [
              _parcelWhat,
              _parcelSize,
              _parcelFragile,
              _parcelSenderName,
              _parcelSenderPhone,
              _parcelRecipientName,
              _parcelRecipientPhone,
            ],
            pickupTitle: 'Collect from',
            pickupNameLabel: 'Pickup place',
            pickupNameHint: 'e.g. Casely-Hayford Hall, Room 12',
            pickupRequired: true,
            notice: 'Nothing is bought. The runner collects it and drops it off. No cash items, please.',
            summary: (v, from) => _limit(_join([
              'Move: ${v['what'] ?? 'an item'}',
              '${_opt(_parcelSize, v['size']).toLowerCase()} size',
              if (v['fragile'] == true) 'fragile',
              if (from != null && from.isNotEmpty) 'from $from',
            ], ' · ')),
          ),
        // Built from the cart by the database; nothing to fill in.
        OrderCategory.shop => CategoryForm(
            fields: const [],
            pickupTitle: 'Pick up at',
            pickupNameLabel: 'Shop',
            budgetLabel: 'Cart total',
            summary: (v, from) => from ?? 'Shop order',
          ),
      };
}

/// One line of a Marketplace order, as saved in orders.details.items.
@immutable
class ShopOrderLine {
  const ShopOrderLine({required this.name, required this.qty, required this.price, this.unit, this.note});

  factory ShopOrderLine.fromJson(Map<String, dynamic> j) => ShopOrderLine(
        name: j['name']?.toString() ?? 'Item',
        qty: (j['qty'] as num?)?.toInt() ?? 1,
        price: (j['price'] as num?)?.toDouble() ?? 0,
        unit: j['unit'] as String?,
        note: j['note'] as String?,
      );

  final String name;
  final int qty;
  final double price;
  final String? unit;
  final String? note;

  double get total => qty * price;
}

extension RunitOrderDetails on RunitOrder {
  /// Readable (label, value) rows for this order's details.
  List<(String, String)> get detailRows => category == OrderCategory.shop
      ? [
          for (final l in shopLines)
            ('${l.qty}× ${l.name}', [ghs(l.total), if (l.note case final n? when n.isNotEmpty) '“$n”'].join(' · ')),
          if (details['shop_phone'] case final String phone) ('Shop phone', phone),
        ]
      : category.form.describe(details);

  /// The cart lines of a Marketplace order (empty for other categories).
  List<ShopOrderLine> get shopLines => [
        for (final l in (details['items'] as List? ?? const []))
          if (l is Map) ShopOrderLine.fromJson(Map<String, dynamic>.from(l)),
      ];

  String? get shopPhone => details['shop_phone'] as String?;

  /// Parcel contacts at either end, when the customer named someone else.
  String? get senderPhone => details['sender_phone'] as String?;
  String? get recipientPhone => details['recipient_phone'] as String?;
}
