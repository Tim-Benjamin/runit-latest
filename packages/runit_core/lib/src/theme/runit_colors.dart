import 'package:flutter/material.dart';

/// RunIt brand palette. Cyprus + Sand are the identity; mint marks anything
/// *live* (runner moving, online, tracking); amber and coral carry status.
///
/// Contrast: Cyprus text on Sand ≈ 9:1 (passes WCAG AAA).
abstract final class RunitColors {
  // ── Cyprus (brand green) ──
  static const cyprus = Color(0xFF004741);
  static const cyprusSoft = Color(0xFF1D615A); // hover / pressed on light
  static const cyprusDeep = Color(0xFF00332F); // dark-mode raised surfaces
  static const cyprusInk = Color(0xFF00211E); // dark-mode background

  // ── Sand (brand neutral) ──
  static const sand = Color(0xFFF0EDE4); // light background
  static const sandDeep = Color(0xFFE5E0D3); // light containers
  static const sandLine = Color(0xFFD5CEBD); // light borders
  static const paper = Color(0xFFFAF8F3); // cards on sand

  // ── Accents ──
  static const mint = Color(0xFF00C9A7); // live / online / tracking
  static const amber = Color(0xFFF2A93B); // pending / waiting / owed
  static const coral = Color(0xFFE0533F); // errors / cancelled / offline
  static const sky = Color(0xFF6C8CFF); // on the way

  // ── Text ──
  static const ink = Color(0xFF12201E);
  static const muted = Color(0xFF5E6D69);
  static const mutedOnDark = Color(0xFF9DB3AE);
}

/// Semantic order/runner status colours, resolved per theme:
///   Theme.of(context).extension<RunitStatusColors>()!.onTheWay
@immutable
class RunitStatusColors extends ThemeExtension<RunitStatusColors> {
  const RunitStatusColors({
    required this.live,
    required this.pending,
    required this.accepted,
    required this.onTheWay,
    required this.arrived,
    required this.delivered,
    required this.cancelled,
  });

  final Color live;
  final Color pending;
  final Color accepted;
  final Color onTheWay;
  final Color arrived;
  final Color delivered;
  final Color cancelled;

  static const light = RunitStatusColors(
    live: Color(0xFF00A88B), // slightly deeper mint so it reads on sand
    pending: Color(0xFFC9821A),
    accepted: RunitColors.cyprus,
    onTheWay: Color(0xFF4A6BE0),
    arrived: Color(0xFF00A88B),
    delivered: RunitColors.muted,
    cancelled: RunitColors.coral,
  );

  static const dark = RunitStatusColors(
    live: RunitColors.mint,
    pending: RunitColors.amber,
    accepted: RunitColors.sand,
    onTheWay: RunitColors.sky,
    arrived: RunitColors.mint,
    delivered: RunitColors.mutedOnDark,
    cancelled: Color(0xFFFF7A66),
  );

  @override
  RunitStatusColors copyWith({
    Color? live,
    Color? pending,
    Color? accepted,
    Color? onTheWay,
    Color? arrived,
    Color? delivered,
    Color? cancelled,
  }) {
    return RunitStatusColors(
      live: live ?? this.live,
      pending: pending ?? this.pending,
      accepted: accepted ?? this.accepted,
      onTheWay: onTheWay ?? this.onTheWay,
      arrived: arrived ?? this.arrived,
      delivered: delivered ?? this.delivered,
      cancelled: cancelled ?? this.cancelled,
    );
  }

  @override
  RunitStatusColors lerp(RunitStatusColors? other, double t) {
    if (other == null) return this;
    return RunitStatusColors(
      live: Color.lerp(live, other.live, t)!,
      pending: Color.lerp(pending, other.pending, t)!,
      accepted: Color.lerp(accepted, other.accepted, t)!,
      onTheWay: Color.lerp(onTheWay, other.onTheWay, t)!,
      arrived: Color.lerp(arrived, other.arrived, t)!,
      delivered: Color.lerp(delivered, other.delivered, t)!,
      cancelled: Color.lerp(cancelled, other.cancelled, t)!,
    );
  }
}

extension RunitThemeX on BuildContext {
  RunitStatusColors get statusColors =>
      Theme.of(this).extension<RunitStatusColors>() ?? RunitStatusColors.light;
}
