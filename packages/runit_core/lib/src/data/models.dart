import 'package:flutter/material.dart';

// Plain models with hand-written fromJson. Column names match the
// Supabase tables in supabase/migrations.

double? _toDouble(Object? v) => switch (v) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s),
      _ => null,
    };

enum CampusStatus {
  comingSoon,
  live,
  paused;

  static CampusStatus parse(Object? raw) => switch (raw) {
        'live' => CampusStatus.live,
        'paused' => CampusStatus.paused,
        _ => CampusStatus.comingSoon,
      };
}

@immutable
class Campus {
  const Campus({
    required this.id,
    required this.code,
    required this.name,
    required this.city,
    required this.status,
    required this.centerLat,
    required this.centerLng,
    this.baseFee,
    this.commissionRate,
    this.debtLimit,
  });

  factory Campus.fromJson(Map<String, dynamic> json) => Campus(
        id: json['id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        city: json['city'] as String? ?? '',
        status: CampusStatus.parse(json['status']),
        centerLat: _toDouble(json['center_lat']) ?? 0,
        centerLng: _toDouble(json['center_lng']) ?? 0,
        baseFee: _toDouble(json['base_fee']),
        commissionRate: _toDouble(json['commission_rate']),
        debtLimit: _toDouble(json['debt_limit']),
      );

  /// Columns to request (skips the PostGIS boundary).
  static const columns =
      'id, code, name, city, status, center_lat, center_lng, base_fee, commission_rate, debt_limit';

  final String id;
  final String code;
  final String name;
  final String city;
  final CampusStatus status;
  final double centerLat;
  final double centerLng;
  final double? baseFee;
  final double? commissionRate;

  /// Commission a runner may owe before "Go online" locks.
  final double? debtLimit;

  bool get isLive => status == CampusStatus.live;
}

@immutable
class Profile {
  const Profile({
    required this.id,
    required this.fullName,
    this.phone,
    this.avatarUrl,
    this.campusId,
  });

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        id: json['id'] as String,
        fullName: json['full_name'] as String? ?? '',
        phone: json['phone'] as String?,
        avatarUrl: json['avatar_url'] as String?,
        campusId: json['campus_id'] as String?,
      );

  final String id;
  final String fullName;
  final String? phone;
  final String? avatarUrl;
  final String? campusId;

  String get firstName {
    final first = fullName.trim().split(RegExp(r'\s+')).first;
    return first.isEmpty ? 'there' : first;
  }
}

enum RunnerStatus {
  pending,
  active,
  suspended,
  rejected;

  static RunnerStatus parse(Object? raw) => RunnerStatus.values.firstWhere(
        (s) => s.name == raw,
        orElse: () => RunnerStatus.pending,
      );
}

enum DeliveryMethod {
  walking('Walking', Icons.directions_walk_rounded),
  bicycle('Bicycle', Icons.pedal_bike_rounded),
  motorbike('Motorbike', Icons.two_wheeler_rounded),
  car('Car', Icons.directions_car_rounded);

  const DeliveryMethod(this.label, this.icon);

  final String label;
  final IconData icon;

  static DeliveryMethod parse(Object? raw) => DeliveryMethod.values.firstWhere(
        (m) => m.name == raw,
        orElse: () => DeliveryMethod.walking,
      );
}

@immutable
class RunnerProfile {
  const RunnerProfile({
    required this.id,
    required this.campusId,
    required this.status,
    required this.deliveryMethod,
    required this.momoNumber,
    required this.isOnline,
    this.momoName,
    this.studentId,
    this.rejectionReason,
    this.rating,
    this.ratingsCount = 0,
  });

  factory RunnerProfile.fromJson(Map<String, dynamic> json) => RunnerProfile(
        id: json['id'] as String,
        campusId: json['campus_id'] as String,
        status: RunnerStatus.parse(json['status']),
        deliveryMethod: DeliveryMethod.parse(json['delivery_method']),
        momoNumber: json['momo_number'] as String? ?? '',
        momoName: json['momo_name'] as String?,
        studentId: json['student_id'] as String?,
        isOnline: json['is_online'] as bool? ?? false,
        rejectionReason: json['rejection_reason'] as String?,
        rating: _toDouble(json['rating']),
        ratingsCount: (json['ratings_count'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String campusId;
  final RunnerStatus status;
  final DeliveryMethod deliveryMethod;
  final String momoNumber;
  final String? momoName;
  final String? studentId;
  final bool isOnline;
  final String? rejectionReason;
  final double? rating;
  final int ratingsCount;
}
