import 'package:supabase_flutter/supabase_flutter.dart';

import 'order_models.dart';

/// Orders: placing, dispatch, delivery. Every write is a database function
/// that checks who is calling (see supabase/migrations/…_orders.sql).
class OrdersRepository {
  OrdersRepository(this._db);

  final SupabaseClient _db;

  static Map<String, dynamic> _row(Object? data) {
    if (data is List && data.isNotEmpty) return Map<String, dynamic>.from(data.first as Map);
    return Map<String, dynamic>.from(data! as Map);
  }

  // ── Customer ─────────────────────────────────────────────────────────────
  Future<OrderQuote> quote({
    required double dropoffLat,
    required double dropoffLng,
    double? pickupLat,
    double? pickupLng,
  }) async {
    final data = await _db.rpc<dynamic>('quote_order', params: {
      'p_dropoff_lat': dropoffLat,
      'p_dropoff_lng': dropoffLng,
      'p_pickup_lat': pickupLat,
      'p_pickup_lng': pickupLng,
    });
    return OrderQuote.fromJson(_row(data));
  }

  Future<RunitOrder> create({
    required OrderCategory category,
    required String description,
    required String dropoffLabel,
    required double dropoffLat,
    required double dropoffLng,
    required double itemBudget,
    String? dropoffNote,
    String? pickupName,
    double? pickupLat,
    double? pickupLng,
    Map<String, Object?> details = const {},
  }) async {
    final data = await _db.rpc<dynamic>('create_order', params: {
      'p_details': details,
      'p_category': category.name,
      'p_description': description,
      'p_dropoff_label': dropoffLabel,
      'p_dropoff_lat': dropoffLat,
      'p_dropoff_lng': dropoffLng,
      'p_item_budget': itemBudget,
      'p_dropoff_note': dropoffNote,
      'p_pickup_name': pickupName,
      'p_pickup_lat': pickupLat,
      'p_pickup_lng': pickupLng,
    });
    return RunitOrder.fromJson(_row(data));
  }

  Future<List<CounterOffer>> counters(String orderId) async {
    final data = await _db.rpc<dynamic>('order_counters', params: {'p_order_id': orderId});
    return (data as List)
        .map((e) => CounterOffer.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> acceptCounter(String orderId, String runnerId) async {
    await _db.rpc<dynamic>('accept_counter', params: {'p_order_id': orderId, 'p_runner_id': runnerId});
  }

  Future<void> cancel(String orderId, {String? reason}) async {
    await _db.rpc<dynamic>('cancel_order', params: {'p_order_id': orderId, 'p_reason': reason});
  }

  /// Rates the runner of a delivered order (once).
  Future<void> rate(String orderId, int stars, {String? comment}) async {
    await _db.rpc<dynamic>('rate_runner', params: {
      'p_order_id': orderId,
      'p_stars': stars,
      'p_comment': comment,
    });
  }

  /// The rating I gave this order, if any.
  Future<OrderRating?> rating(String orderId) async {
    final row =
        await _db.from('order_ratings').select('stars, comment').eq('order_id', orderId).maybeSingle();
    return row == null ? null : OrderRating.fromJson(row);
  }

  /// Keeps dispatch moving while the customer waits (works even without pg_cron).
  Future<void> nudge(String orderId) async {
    await _db.rpc<dynamic>('nudge_order', params: {'p_order_id': orderId});
  }

  // ── Both sides ───────────────────────────────────────────────────────────
  Future<OrderContact?> contact(String orderId) async {
    final data = await _db.rpc<dynamic>('order_contact', params: {'p_order_id': orderId});
    if (data is! List || data.isEmpty) return null;
    return OrderContact.fromJson(Map<String, dynamic>.from(data.first as Map));
  }

  /// Pickup & drop: who to call at each end (null when there's no one, or
  /// when you're not allowed to see them).
  Future<ParcelPhones?> parcelPhones(String orderId) async {
    final data = await _db.rpc<dynamic>('order_parcel_phones', params: {'p_order_id': orderId});
    if (data is! List || data.isEmpty) return null;
    final row = data.first as Map;
    return ParcelPhones(
      sender: row['sender_phone'] as String?,
      recipient: row['recipient_phone'] as String?,
    );
  }

  Stream<RunitOrder?> watchOrder(String orderId) => _db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('id', orderId)
      .map((rows) => rows.isEmpty ? null : RunitOrder.fromJson(rows.first));

  Stream<List<OrderEvent>> watchEvents(String orderId) => _db
      .from('order_events')
      .stream(primaryKey: ['id'])
      .eq('order_id', orderId)
      .order('id', ascending: true)
      .map((rows) => rows.map(OrderEvent.fromJson).toList());

  Stream<List<RunitOrder>> watchMyOrders(String customerId) => _db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('customer_id', customerId)
      .order('created_at')
      .limit(50)
      .map((rows) => rows.map(RunitOrder.fromJson).toList());

  // ── Runner ───────────────────────────────────────────────────────────────
  Future<void> updateLocation(double lat, double lng, {double? heading, double? speed}) async {
    await _db.rpc<dynamic>('update_my_location', params: {
      'p_lat': lat,
      'p_lng': lng,
      'p_heading': heading,
      'p_speed': speed,
    });
  }

  /// The runner's live position on one of my deliveries (customer side).
  /// RLS only returns it while that delivery is in progress.
  Stream<RunnerLocation?> watchRunnerLocation(String runnerId) => _db
      .from('runner_locations')
      .stream(primaryKey: ['runner_id'])
      .eq('runner_id', runnerId)
      .map((rows) => rows.isEmpty ? null : RunnerLocation.fromJson(rows.first));

  Future<RunitOrder> accept(String orderId) async {
    final data = await _db.rpc<dynamic>('accept_order', params: {'p_order_id': orderId});
    return RunitOrder.fromJson(_row(data));
  }

  Future<void> counter(String orderId, double fee) async {
    await _db.rpc<dynamic>('counter_order', params: {'p_order_id': orderId, 'p_fee': fee});
  }

  Future<void> decline(String orderId) async {
    await _db.rpc<dynamic>('decline_offer', params: {'p_order_id': orderId});
  }

  /// Tells the customer I'm buying now; they can't cancel after this.
  Future<void> startBuying(String orderId) async {
    await _db.rpc<dynamic>('start_buying', params: {'p_order_id': orderId});
  }

  /// accepted → on_the_way (needs [itemCost]) → arrived → delivered.
  Future<RunitOrder> advance(String orderId, {double? itemCost}) async {
    final data = await _db.rpc<dynamic>('advance_order', params: {
      'p_order_id': orderId,
      'p_item_cost': itemCost,
    });
    return RunitOrder.fromJson(_row(data));
  }

  Future<void> release(String orderId, {String? reason}) async {
    await _db.rpc<dynamic>('runner_release_order', params: {'p_order_id': orderId, 'p_reason': reason});
  }

  Future<RunitOrder?> order(String orderId) async {
    final row = await _db.from('orders').select().eq('id', orderId).maybeSingle();
    return row == null ? null : RunitOrder.fromJson(row);
  }

  /// Offers addressed to this runner (ringing ones are the interesting part).
  Stream<List<OrderOffer>> watchMyOffers(String runnerId) => _db
      .from('order_offers')
      .stream(primaryKey: ['id'])
      .eq('runner_id', runnerId)
      .order('id')
      .limit(20)
      .map((rows) => rows.map(OrderOffer.fromJson).toList());

  /// Orders I've carried, newest first (earnings).
  Stream<List<RunitOrder>> watchMyDeliveries(String runnerId) => _db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('runner_id', runnerId)
      .order('created_at')
      .limit(200)
      .map((rows) => rows.map(RunitOrder.fromJson).toList());

  /// Everything on the campus this runner can see: the open feed plus their
  /// own deliveries (RLS decides; we sort it out client-side).
  Stream<List<RunitOrder>> watchCampusOrders(String campusId) => _db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('campus_id', campusId)
      .order('created_at')
      .limit(60)
      .map((rows) => rows.map(RunitOrder.fromJson).toList());
}
