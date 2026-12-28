import 'package:flutter/material.dart';

import '../theme/runit_colors.dart';
import 'models.dart';

double? _d(Object? v) => switch (v) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s),
      _ => null,
    };

DateTime? _t(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// "GH₵ 12.50"
String ghs(num? value) => 'GH₵ ${(value ?? 0).toStringAsFixed(2)}';

/// "850 m" / "1.2 km"
String distanceLabel(int? metres) {
  if (metres == null) return '—';
  if (metres < 1000) return '$metres m';
  return '${(metres / 1000).toStringAsFixed(1)} km';
}

enum OrderStatus {
  pending('Finding a runner'),
  accepted('Runner assigned'),
  onTheWay('On the way'),
  arrived('Runner has arrived'),
  delivered('Delivered'),
  cancelled('Cancelled'),
  expired('No runner found');

  const OrderStatus(this.label);

  final String label;

  static OrderStatus parse(Object? raw) => switch (raw) {
        'accepted' => OrderStatus.accepted,
        'on_the_way' => OrderStatus.onTheWay,
        'arrived' => OrderStatus.arrived,
        'delivered' => OrderStatus.delivered,
        'cancelled' => OrderStatus.cancelled,
        'expired' => OrderStatus.expired,
        _ => OrderStatus.pending,
      };

  bool get isActive =>
      this == pending || this == accepted || this == onTheWay || this == arrived;

  /// A runner is attached and working on it.
  bool get isInProgress => this == accepted || this == onTheWay || this == arrived;

  bool get isClosed => !isActive;

  Color color(BuildContext context) {
    final c = context.statusColors;
    return switch (this) {
      OrderStatus.pending => c.pending,
      OrderStatus.accepted => c.accepted,
      OrderStatus.onTheWay => c.onTheWay,
      OrderStatus.arrived => c.arrived,
      OrderStatus.delivered => c.delivered,
      OrderStatus.cancelled || OrderStatus.expired => c.cancelled,
    };
  }
}

/// The four things RunIt does (same as the original app), plus [shop]:
/// orders placed from a Marketplace cart.
enum OrderCategory {
  food('Food', Icons.restaurant_rounded),
  groceries('Groceries', Icons.local_grocery_store_rounded),
  gas('Gas refill', Icons.local_fire_department_rounded),
  parcel('Pickup & drop', Icons.local_shipping_rounded),
  shop('Shop order', Icons.storefront_rounded);

  const OrderCategory(this.label, this.icon);

  final String label;
  final IconData icon;

  /// The categories a customer can request from the "new order" form.
  /// Shop orders come from the Marketplace instead.
  static const requestable = [food, groceries, gas, parcel];

  /// Unknown or retired values (test orders from earlier builds) show as
  /// Groceries, the most general category.
  static OrderCategory parse(Object? raw) =>
      OrderCategory.values.firstWhere((c) => c.name == raw, orElse: () => OrderCategory.groceries);

  String get hint => switch (this) {
        food => 'e.g. 2 packs of jollof with chicken from Auntie Esi’s',
        groceries => 'e.g. 1 loaf of sugar bread, 2 Milo sachets, a crate of eggs',
        gas => 'e.g. Refill my 6 kg cylinder (I’ll hand it over at the door)',
        parcel => 'e.g. My laptop charger from my friend at Casford',
        shop => '',
      };

  /// One line under the category name on the home grid.
  String get tagline => switch (this) {
        food => 'From any joint on campus',
        groceries => 'Shop or market run',
        gas => 'Collect, refill, return',
        parcel => 'Move anything A → B',
        shop => 'From the Marketplace',
      };

  /// Pickup & drop moves something you already have; nothing is bought.
  bool get buysItems => this != parcel;
}

@immutable
class RunitOrder {
  const RunitOrder({
    required this.id,
    required this.number,
    required this.campusId,
    required this.customerId,
    required this.category,
    required this.description,
    required this.dropoffLabel,
    required this.dropoffLat,
    required this.dropoffLng,
    required this.distanceM,
    required this.itemBudget,
    required this.suggestedFee,
    required this.status,
    required this.dispatchWave,
    required this.createdAt,
    this.details = const {},
    this.runnerId,
    this.pickupName,
    this.pickupLat,
    this.pickupLng,
    this.dropoffNote,
    this.itemCost,
    this.fee,
    this.commission,
    this.cancelReason,
    this.acceptedAt,
    this.buyingAt,
    this.pickedUpAt,
    this.arrivedAt,
    this.deliveredAt,
  });

  factory RunitOrder.fromJson(Map<String, dynamic> j) => RunitOrder(
        id: j['id'] as String,
        number: (j['number'] as num?)?.toInt() ?? 0,
        campusId: j['campus_id'] as String,
        customerId: j['customer_id'] as String,
        runnerId: j['runner_id'] as String?,
        category: OrderCategory.parse(j['category']),
        description: j['description'] as String? ?? '',
        details: j['details'] is Map ? Map<String, dynamic>.from(j['details'] as Map) : const {},
        pickupName: j['pickup_name'] as String?,
        pickupLat: _d(j['pickup_lat']),
        pickupLng: _d(j['pickup_lng']),
        dropoffLabel: j['dropoff_label'] as String? ?? '',
        dropoffNote: j['dropoff_note'] as String?,
        dropoffLat: _d(j['dropoff_lat']) ?? 0,
        dropoffLng: _d(j['dropoff_lng']) ?? 0,
        distanceM: (j['distance_m'] as num?)?.toInt() ?? 0,
        itemBudget: _d(j['item_budget']) ?? 0,
        itemCost: _d(j['item_cost']),
        suggestedFee: _d(j['suggested_fee']) ?? 0,
        fee: _d(j['fee']),
        commission: _d(j['commission']),
        status: OrderStatus.parse(j['status']),
        dispatchWave: (j['dispatch_wave'] as num?)?.toInt() ?? 0,
        cancelReason: j['cancel_reason'] as String?,
        createdAt: _t(j['created_at']) ?? DateTime.now(),
        acceptedAt: _t(j['accepted_at']),
        buyingAt: _t(j['buying_at']),
        pickedUpAt: _t(j['picked_up_at']),
        arrivedAt: _t(j['arrived_at']),
        deliveredAt: _t(j['delivered_at']),
      );

  final String id;
  final int number;
  final String campusId;
  final String customerId;
  final String? runnerId;
  final OrderCategory category;
  final String description;

  /// Per-category answers (see order_details.dart).
  final Map<String, dynamic> details;
  final String? pickupName;
  final double? pickupLat;
  final double? pickupLng;
  final String dropoffLabel;
  final String? dropoffNote;
  final double dropoffLat;
  final double dropoffLng;
  final int distanceM;
  final double itemBudget;
  final double? itemCost;
  final double suggestedFee;
  final double? fee;
  final double? commission;
  final OrderStatus status;
  final int dispatchWave;
  final String? cancelReason;
  final DateTime createdAt;
  final DateTime? acceptedAt;
  /// The runner has started buying: the customer can't cancel any more.
  final DateTime? buyingAt;
  final DateTime? pickedUpAt;
  final DateTime? arrivedAt;
  final DateTime? deliveredAt;

  double get agreedFee => fee ?? suggestedFee;

  /// What the customer hands over in cash: items + delivery fee.
  double get amountDue => (itemCost ?? itemBudget) + agreedFee;

  bool get canCustomerCancel =>
      status == OrderStatus.pending || (status == OrderStatus.accepted && buyingAt == null);

  bool get hasPickupPoint => pickupLat != null && pickupLng != null;

  String get title => '#$number · ${category.label}';
}

enum OfferStatus {
  ringing, accepted, declined, missed, countered, superseded;

  static OfferStatus parse(Object? raw) =>
      OfferStatus.values.firstWhere((s) => s.name == raw, orElse: () => OfferStatus.superseded);
}

@immutable
class OrderOffer {
  const OrderOffer({
    required this.id,
    required this.orderId,
    required this.runnerId,
    required this.wave,
    required this.status,
    this.counterFee,
    this.distanceM,
    this.expiresAt,
  });

  factory OrderOffer.fromJson(Map<String, dynamic> j) => OrderOffer(
        id: (j['id'] as num).toInt(),
        orderId: j['order_id'] as String,
        runnerId: j['runner_id'] as String,
        wave: (j['wave'] as num?)?.toInt() ?? 0,
        status: OfferStatus.parse(j['status']),
        counterFee: _d(j['counter_fee']),
        distanceM: (j['distance_m'] as num?)?.toInt(),
        expiresAt: _t(j['expires_at']),
      );

  final int id;
  final String orderId;
  final String runnerId;
  final int wave;
  final OfferStatus status;
  final double? counterFee;
  final int? distanceM;
  final DateTime? expiresAt;

  bool get isLiveRing =>
      status == OfferStatus.ringing && (expiresAt?.isAfter(DateTime.now()) ?? false);
}

@immutable
class OrderQuote {
  const OrderQuote({
    required this.campusId,
    required this.campusCode,
    required this.distanceM,
    required this.suggestedFee,
    required this.itemCap,
    required this.isOpen,
    required this.opensAt,
    required this.closesAt,
  });

  factory OrderQuote.fromJson(Map<String, dynamic> j) => OrderQuote(
        campusId: j['campus_id'] as String,
        campusCode: j['campus_code'] as String? ?? '',
        distanceM: (j['distance_m'] as num?)?.toInt() ?? 0,
        suggestedFee: _d(j['suggested_fee']) ?? 0,
        itemCap: _d(j['item_cap']) ?? 0,
        isOpen: j['is_open'] as bool? ?? true,
        opensAt: (j['opens_at'] as String? ?? '').padRight(5).substring(0, 5),
        closesAt: (j['closes_at'] as String? ?? '').padRight(5).substring(0, 5),
      );

  final String campusId;
  final String campusCode;
  final int distanceM;
  final double suggestedFee;
  final double itemCap;
  final bool isOpen;
  final String opensAt;
  final String closesAt;
}

@immutable
class CounterOffer {
  const CounterOffer({
    required this.runnerId,
    required this.firstName,
    required this.counterFee,
    required this.deliveryMethod,
    required this.deliveriesCount,
    this.rating,
    this.ratingsCount = 0,
  });

  factory CounterOffer.fromJson(Map<String, dynamic> j) => CounterOffer(
        runnerId: j['runner_id'] as String,
        firstName: j['first_name'] as String? ?? 'Runner',
        counterFee: _d(j['counter_fee']) ?? 0,
        deliveryMethod: DeliveryMethod.parse(j['delivery_method']),
        deliveriesCount: (j['deliveries_count'] as num?)?.toInt() ?? 0,
        rating: _d(j['rating']),
        ratingsCount: (j['ratings_count'] as num?)?.toInt() ?? 0,
      );

  final String runnerId;
  final String firstName;
  final double counterFee;
  final DeliveryMethod deliveryMethod;
  final int deliveriesCount;
  final double? rating;
  final int ratingsCount;
}

@immutable
class OrderContact {
  const OrderContact({
    required this.role,
    required this.fullName,
    this.phone,
    this.avatarUrl,
    this.deliveryMethod,
    this.deliveriesCount,
    this.rating,
    this.ratingsCount = 0,
  });

  factory OrderContact.fromJson(Map<String, dynamic> j) => OrderContact(
        role: j['role'] as String? ?? '',
        fullName: j['full_name'] as String? ?? '',
        phone: j['phone'] as String?,
        avatarUrl: j['avatar_url'] as String?,
        deliveryMethod:
            j['delivery_method'] == null ? null : DeliveryMethod.parse(j['delivery_method']),
        deliveriesCount: (j['deliveries_count'] as num?)?.toInt(),
        rating: _d(j['rating']),
        ratingsCount: (j['ratings_count'] as num?)?.toInt() ?? 0,
      );

  final String role;
  final String fullName;
  final String? phone;
  final String? avatarUrl;
  final DeliveryMethod? deliveryMethod;
  final int? deliveriesCount;
  final double? rating;
  final int ratingsCount;

  String get firstName {
    final f = fullName.trim().split(RegExp(r'\s+')).first;
    return f.isEmpty ? (role == 'runner' ? 'Your runner' : 'Customer') : f;
  }
}

/// Phone numbers at either end of a Pickup & drop. The database only returns
/// them to the customer, and to the assigned runner during the delivery.
@immutable
class ParcelPhones {
  const ParcelPhones({this.sender, this.recipient});

  final String? sender;
  final String? recipient;
}

/// The rating a customer gave for one delivery.
@immutable
class OrderRating {
  const OrderRating({required this.stars, this.comment});

  factory OrderRating.fromJson(Map<String, dynamic> j) => OrderRating(
        stars: (j['stars'] as num?)?.toInt() ?? 0,
        comment: j['comment'] as String?,
      );

  final int stars;
  final String? comment;
}

@immutable
class OrderEvent {
  const OrderEvent({required this.id, required this.kind, required this.createdAt, this.note});

  factory OrderEvent.fromJson(Map<String, dynamic> j) => OrderEvent(
        id: (j['id'] as num).toInt(),
        kind: j['kind'] as String? ?? '',
        note: j['note'] as String?,
        createdAt: _t(j['created_at']) ?? DateTime.now(),
      );

  final int id;
  final String kind;
  final String? note;
  final DateTime createdAt;
}

/// A runner's latest reported position (live tracking).
@immutable
class RunnerLocation {
  const RunnerLocation({
    required this.runnerId,
    required this.lat,
    required this.lng,
    required this.updatedAt,
    this.heading,
    this.speed,
  });

  factory RunnerLocation.fromJson(Map<String, dynamic> j) => RunnerLocation(
        runnerId: j['runner_id'] as String,
        lat: _d(j['lat']) ?? 0,
        lng: _d(j['lng']) ?? 0,
        heading: _d(j['heading']),
        speed: _d(j['speed']),
        updatedAt: _t(j['updated_at']) ?? DateTime.now(),
      );

  final String runnerId;
  final double lat;
  final double lng;
  final double? heading;

  /// Metres per second, as reported by the phone.
  final double? speed;
  final DateTime updatedAt;

  /// Older than this and we say "last seen …" instead of showing it as live.
  bool get isFresh => DateTime.now().difference(updatedAt) < const Duration(minutes: 2);
}
