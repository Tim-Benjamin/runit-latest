import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_kind.dart';
import 'order_models.dart';
import 'providers.dart';

// ════════════════════════════════════════════════════════════════════════════
// Marketplace: shops and items added by admins (see …_marketplace.sql).
// Shown views/likes already include the admin's boost.
// ════════════════════════════════════════════════════════════════════════════

double _d(Object? v) => switch (v) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s) ?? 0,
      _ => 0,
    };

int _i(Object? v) => v is num ? v.toInt() : 0;

enum ShopKind {
  food('Food', '🍲', Icons.restaurant_rounded),
  printing('Printing', '🖨', Icons.print_rounded),
  gadgets('Gadgets', '🎧', Icons.headphones_rounded),
  groceries('Groceries', '🛒', Icons.local_grocery_store_rounded),
  fashion('Fashion', '👟', Icons.checkroom_rounded),
  beauty('Beauty', '💄', Icons.spa_rounded),
  stationery('Stationery', '✏️', Icons.edit_rounded),
  services('Services', '🧰', Icons.handyman_rounded),
  other('Other', '🛍', Icons.storefront_rounded);

  const ShopKind(this.label, this.emoji, this.icon);

  final String label;
  final String emoji;
  final IconData icon;

  static ShopKind parse(Object? v) => ShopKind.values.firstWhere((k) => k.name == v, orElse: () => ShopKind.other);
}

@immutable
class Shop {
  const Shop({
    required this.id,
    required this.name,
    required this.kind,
    required this.lat,
    required this.lng,
    required this.isOpen,
    required this.isFeatured,
    required this.views,
    required this.likes,
    required this.liked,
    required this.itemsCount,
    this.tagline,
    this.description,
    this.logoUrl,
    this.coverUrl,
    this.phone,
    this.locationLabel,
    this.hours,
  });

  factory Shop.fromJson(Map<String, dynamic> j) => Shop(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Shop',
        kind: ShopKind.parse(j['kind']),
        tagline: j['tagline'] as String?,
        description: j['description'] as String?,
        logoUrl: j['logo_url'] as String?,
        coverUrl: j['cover_url'] as String?,
        phone: j['phone'] as String?,
        locationLabel: j['location_label'] as String?,
        lat: _d(j['lat']),
        lng: _d(j['lng']),
        hours: j['hours'] as String?,
        isOpen: j['is_open'] as bool? ?? true,
        isFeatured: j['is_featured'] as bool? ?? false,
        views: _i(j['views']),
        likes: _i(j['likes']),
        liked: j['liked'] as bool? ?? false,
        itemsCount: _i(j['items_count']),
      );

  final String id;
  final String name;
  final ShopKind kind;
  final String? tagline;
  final String? description;
  final String? logoUrl;
  final String? coverUrl;
  final String? phone;
  final String? locationLabel;
  final double lat;
  final double lng;
  final String? hours;
  final bool isOpen;
  final bool isFeatured;
  final int views;
  final int likes;
  final bool liked;
  final int itemsCount;
}

@immutable
class ShopItem {
  const ShopItem({
    required this.id,
    required this.shopId,
    required this.shopName,
    required this.shopIsOpen,
    required this.shopKind,
    required this.name,
    required this.price,
    required this.images,
    required this.inStock,
    required this.isFeatured,
    required this.views,
    required this.likes,
    required this.liked,
    this.shopLogoUrl,
    this.description,
    this.compareAtPrice,
    this.unit,
  });

  factory ShopItem.fromJson(Map<String, dynamic> j) => ShopItem(
        id: j['id'] as String,
        shopId: j['shop_id'] as String,
        shopName: j['shop_name'] as String? ?? 'Shop',
        shopLogoUrl: j['shop_logo_url'] as String?,
        shopIsOpen: j['shop_is_open'] as bool? ?? true,
        shopKind: ShopKind.parse(j['shop_kind']),
        name: j['name'] as String? ?? 'Item',
        description: j['description'] as String?,
        price: _d(j['price']),
        compareAtPrice: j['compare_at_price'] == null ? null : _d(j['compare_at_price']),
        unit: j['unit'] as String?,
        images: [for (final u in (j['images'] as List? ?? const [])) if (u is String && u.isNotEmpty) u],
        inStock: j['in_stock'] as bool? ?? true,
        isFeatured: j['is_featured'] as bool? ?? false,
        views: _i(j['views']),
        likes: _i(j['likes']),
        liked: j['liked'] as bool? ?? false,
      );

  final String id;
  final String shopId;
  final String shopName;
  final String? shopLogoUrl;
  final bool shopIsOpen;
  final ShopKind shopKind;
  final String name;
  final String? description;
  final double price;
  final double? compareAtPrice;
  final String? unit;
  final List<String> images;
  final bool inStock;
  final bool isFeatured;
  final int views;
  final int likes;
  final bool liked;

  bool get canOrder => inStock && shopIsOpen;

  /// Same keys as market_items(), so [ShopItem.fromJson] reads it back
  /// (used to keep the cart across app restarts).
  Map<String, dynamic> toJson() => {
        'id': id,
        'shop_id': shopId,
        'shop_name': shopName,
        'shop_logo_url': shopLogoUrl,
        'shop_is_open': shopIsOpen,
        'shop_kind': shopKind.name,
        'name': name,
        'description': description,
        'price': price,
        'compare_at_price': compareAtPrice,
        'unit': unit,
        'images': images,
        'in_stock': inStock,
        'is_featured': isFeatured,
        'views': views,
        'likes': likes,
        'liked': liked,
      };

  /// "−14%" when there's an old price.
  int? get percentOff {
    final was = compareAtPrice;
    if (was == null || was <= price || was == 0) return null;
    return ((1 - price / was) * 100).round();
  }
}

/// What the app filters shops and items by.
typedef MarketQuery = ({String? kind, String? search});
typedef ItemsQuery = ({String? shopId, String? kind, String? search, bool featured});

class MarketRepository {
  MarketRepository(this._db);

  final SupabaseClient _db;

  static List<Map<String, dynamic>> _rows(Object? data) =>
      [for (final r in (data as List? ?? const [])) Map<String, dynamic>.from(r as Map)];

  Future<List<Shop>> shops({String? kind, String? search}) async {
    final data = await _db.rpc<dynamic>('market_shops', params: {'p_kind': kind, 'p_search': search});
    return _rows(data).map(Shop.fromJson).toList();
  }

  Future<List<ShopItem>> items({String? shopId, String? kind, String? search, bool featured = false, int limit = 60}) async {
    final data = await _db.rpc<dynamic>('market_items', params: {
      'p_shop_id': shopId,
      'p_kind': kind,
      'p_search': search,
      'p_featured': featured,
      'p_limit': limit,
    });
    return _rows(data).map(ShopItem.fromJson).toList();
  }

  Future<ShopItem?> item(String id) async {
    final data = await _db.rpc<dynamic>('market_items', params: {'p_item_id': id, 'p_limit': 1});
    final rows = _rows(data);
    return rows.isEmpty ? null : ShopItem.fromJson(rows.first);
  }

  /// Counts one view per person; returns the views to show.
  Future<int> view(String target, String id) async {
    final data = await _db.rpc<dynamic>('market_view', params: {'p_target': target, 'p_id': id});
    return _i(data);
  }

  Future<({bool liked, int likes})> toggleLike(String target, String id) async {
    final data = await _db.rpc<dynamic>('market_toggle_like', params: {'p_target': target, 'p_id': id});
    final row = _rows(data).firstOrNull ?? const {};
    return (liked: row['liked'] as bool? ?? false, likes: _i(row['likes']));
  }

  /// Places the cart as one order. Prices are taken from the database.
  Future<RunitOrder> createShopOrder({
    required String shopId,
    required List<({String itemId, int qty, String? note})> lines,
    required String dropoffLabel,
    required double dropoffLat,
    required double dropoffLng,
    String? dropoffNote,
  }) async {
    final data = await _db.rpc<dynamic>('create_shop_order', params: {
      'p_shop_id': shopId,
      'p_items': [
        for (final l in lines)
          {'item_id': l.itemId, 'qty': l.qty, if (l.note != null && l.note!.trim().isNotEmpty) 'note': l.note!.trim()},
      ],
      'p_dropoff_label': dropoffLabel,
      'p_dropoff_lat': dropoffLat,
      'p_dropoff_lng': dropoffLng,
      'p_dropoff_note': dropoffNote,
    });
    final row = data is List ? data.first : data;
    return RunitOrder.fromJson(Map<String, dynamic>.from(row as Map));
  }
}

// ── Providers ───────────────────────────────────────────────────────────────
final marketRepositoryProvider = Provider<MarketRepository>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    throw StateError('Supabase is not configured. Fill in env.json.');
  }
  return MarketRepository(Supabase.instance.client);
});

final marketShopsProvider = FutureProvider.autoDispose.family<List<Shop>, MarketQuery>((ref, q) {
  ref.watch(myProfileProvider.select((p) => p.value?.campusId));
  return ref.watch(marketRepositoryProvider).shops(kind: q.kind, search: q.search);
});

final marketItemsProvider = FutureProvider.autoDispose.family<List<ShopItem>, ItemsQuery>((ref, q) {
  ref.watch(myProfileProvider.select((p) => p.value?.campusId));
  return ref.watch(marketRepositoryProvider)
      .items(shopId: q.shopId, kind: q.kind, search: q.search, featured: q.featured);
});

final marketItemProvider = FutureProvider.autoDispose.family<ShopItem?, String>((ref, id) {
  return ref.watch(marketRepositoryProvider).item(id);
});

/// One shop by id (from my campus's list).
final marketShopProvider = FutureProvider.autoDispose.family<Shop?, String>((ref, id) async {
  final all = await ref.watch(marketShopsProvider((kind: null, search: null)).future);
  return all.where((s) => s.id == id).firstOrNull;
});

/// Live likes/views the person changed this session, so every card showing
/// the same item agrees without refetching. Key: "item:<id>" / "shop:<id>".
@immutable
class Engagement {
  const Engagement({required this.views, required this.likes, required this.liked});

  final int views;
  final int likes;
  final bool liked;

  Engagement copyWith({int? views, int? likes, bool? liked}) =>
      Engagement(views: views ?? this.views, likes: likes ?? this.likes, liked: liked ?? this.liked);
}

class EngagementNotifier extends Notifier<Map<String, Engagement>> {
  @override
  Map<String, Engagement> build() => const {};

  Engagement of(String key, Engagement fallback) => state[key] ?? fallback;

  void _put(String key, Engagement e) => state = {...state, key: e};

  /// Records a view once per session; the server counts once per person.
  Future<void> view(String target, String id, Engagement current) async {
    final key = '$target:$id';
    if (state.containsKey(key)) return;
    _put(key, current);
    try {
      final views = await ref.read(marketRepositoryProvider).view(target, id);
      _put(key, (state[key] ?? current).copyWith(views: views));
    } catch (_) {}
  }

  /// Flips the like at once, then settles on the server's number.
  Future<void> toggleLike(String target, String id, Engagement current) async {
    final key = '$target:$id';
    final now = state[key] ?? current;
    _put(key, now.copyWith(liked: !now.liked, likes: now.likes + (now.liked ? -1 : 1)));
    try {
      final r = await ref.read(marketRepositoryProvider).toggleLike(target, id);
      _put(key, (state[key] ?? now).copyWith(liked: r.liked, likes: r.likes));
    } catch (_) {
      _put(key, now);
      rethrow;
    }
  }
}

final engagementProvider = NotifierProvider<EngagementNotifier, Map<String, Engagement>>(EngagementNotifier.new);

extension ShopItemEngagement on ShopItem {
  Engagement get engagement => Engagement(views: views, likes: likes, liked: liked);
}

extension ShopEngagement on Shop {
  Engagement get engagement => Engagement(views: views, likes: likes, liked: liked);
}
