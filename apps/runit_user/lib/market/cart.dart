import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

@immutable
class CartLine {
  const CartLine({required this.item, required this.qty, this.note});

  final ShopItem item;
  final int qty;
  final String? note;

  double get total => item.price * qty;

  CartLine copyWith({ShopItem? item, int? qty, String? note}) =>
      CartLine(item: item ?? this.item, qty: qty ?? this.qty, note: note ?? this.note);

  Map<String, dynamic> toJson() => {'item': item.toJson(), 'qty': qty, 'note': note};

  static CartLine? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return CartLine(
        item: ShopItem.fromJson(Map<String, dynamic>.from(j['item'] as Map)),
        qty: ((j['qty'] as num?)?.toInt() ?? 1).clamp(1, CartNotifier.maxQty),
        note: j['note'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

/// One shop at a time: a runner picks everything up in one stop.
@immutable
class Cart {
  const Cart({this.lines = const []});

  final List<CartLine> lines;

  bool get isEmpty => lines.isEmpty;
  String? get shopId => lines.firstOrNull?.item.shopId;
  String? get shopName => lines.firstOrNull?.item.shopName;
  String? get shopLogoUrl => lines.firstOrNull?.item.shopLogoUrl;
  int get count => lines.fold(0, (n, l) => n + l.qty);
  double get total => lines.fold(0, (n, l) => n + l.total);

  int qtyOf(String itemId) => lines.where((l) => l.item.id == itemId).firstOrNull?.qty ?? 0;
}

enum CartAdd { added, otherShop }

/// The cart, saved on the phone so it survives closing the app.
/// It belongs to one person on one campus; anything else starts empty.
class CartNotifier extends Notifier<Cart> {
  static const maxQty = 20;
  static const maxLines = 30;
  static const _key = 'market_cart_v1';
  static const _maxAge = Duration(days: 7);

  String? _user;
  String? _campus;
  bool _refreshed = false;

  @override
  Cart build() {
    final user = ref.watch(currentUserIdProvider);
    final campus = ref.watch(myProfileProvider.select((p) => p.value?.campusId));
    _user = user;
    _campus = campus;
    final restored = _restore(user, campus);
    if (restored.lines.isNotEmpty && campus != null && !_refreshed) {
      _refreshed = true;
      Future.microtask(_refreshFromServer);
    }
    return restored;
  }

  Cart _restore(String? user, String? campus) {
    String? raw;
    try {
      raw = ref.read(sharedPreferencesProvider).getString(_key);
    } catch (_) {
      return const Cart(); // tests / no prefs
    }
    if (raw == null || user == null) return const Cart();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['user'] != user) return const Cart();
      // Before the profile loads we don't know the campus yet; keep the cart
      // and check again when it arrives.
      if (campus != null && j['campus'] != null && j['campus'] != campus) return const Cart();
      final saved = DateTime.tryParse(j['saved_at'] as String? ?? '');
      if (saved == null || DateTime.now().difference(saved) > _maxAge) return const Cart();
      final lines = [for (final l in (j['lines'] as List? ?? const [])) CartLine.fromJson(l)];
      return Cart(lines: lines.whereType<CartLine>().toList());
    } catch (_) {
      return const Cart();
    }
  }

  void _set(Cart cart) {
    state = cart;
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      if (cart.isEmpty || _user == null) {
        prefs.remove(_key);
        return;
      }
      prefs.setString(
        _key,
        jsonEncode({
          'user': _user,
          'campus': _campus,
          'saved_at': DateTime.now().toIso8601String(),
          'lines': [for (final l in cart.lines) l.toJson()],
        }),
      );
    } catch (_) {
      // No prefs (tests): the cart just lives in memory.
    }
  }

  /// A saved cart may be days old: pick up new prices, photos and stock,
  /// and drop anything the shop has removed.
  Future<void> _refreshFromServer() async {
    final shopId = state.shopId;
    if (shopId == null) return;
    try {
      final fresh = await ref.read(marketRepositoryProvider).items(shopId: shopId, limit: 200);
      final byId = {for (final i in fresh) i.id: i};
      _set(Cart(lines: [
        for (final l in state.lines)
          if (byId[l.item.id] case final item?) l.copyWith(item: item),
      ]));
    } catch (_) {
      // Offline: keep what we have; checkout re-checks on the server anyway.
    }
  }

  /// Adds [qty] of [item]. Returns [CartAdd.otherShop] (and changes nothing)
  /// when the cart holds another shop's items, unless [replace] is set.
  CartAdd add(ShopItem item, {int qty = 1, String? note, bool replace = false}) {
    final shop = state.shopId;
    var lines = [...state.lines];
    if (shop != null && shop != item.shopId) {
      if (!replace) return CartAdd.otherShop;
      lines = [];
    }
    final i = lines.indexWhere((l) => l.item.id == item.id);
    if (i >= 0) {
      lines[i] = CartLine(
        item: item,
        qty: (lines[i].qty + qty).clamp(1, maxQty),
        note: (note == null || note.trim().isEmpty) ? lines[i].note : note.trim(),
      );
    } else {
      if (lines.length >= maxLines) return CartAdd.added;
      lines.add(CartLine(item: item, qty: qty.clamp(1, maxQty), note: note?.trim()));
    }
    _set(Cart(lines: lines));
    return CartAdd.added;
  }

  void setQty(String itemId, int qty) {
    _set(Cart(lines: [
      for (final l in state.lines)
        if (l.item.id != itemId) l else if (qty > 0) l.copyWith(qty: qty.clamp(1, maxQty)),
    ]));
  }

  void setNote(String itemId, String note) {
    _set(Cart(lines: [
      for (final l in state.lines) l.item.id == itemId ? CartLine(item: l.item, qty: l.qty, note: note.trim()) : l,
    ]));
  }

  void clear() => _set(const Cart());
}

final cartProvider = NotifierProvider<CartNotifier, Cart>(CartNotifier.new);
