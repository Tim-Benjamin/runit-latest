import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_kind.dart';

/// What the user picked in Settings → Animations.
enum MotionPreference {
  /// Follow the phone's accessibility "Remove animations" setting.
  system,
  full,
  reduced,
  off;

  String get label => switch (this) {
        MotionPreference.system => 'Match my phone',
        MotionPreference.full => 'Full',
        MotionPreference.reduced => 'Reduced',
        MotionPreference.off => 'Off',
      };

  String get description => switch (this) {
        MotionPreference.system =>
          'Full motion, unless "Remove animations" is on in your phone settings.',
        MotionPreference.full =>
          'Every transition, live effect and celebration. Best on newer phones.',
        MotionPreference.reduced =>
          'Only motion that tells you something — status changes, the runner moving. Lighter on battery.',
        MotionPreference.off => 'Screens change instantly. No movement at all.',
      };
}

/// What the app actually does after resolving [MotionPreference.system].
enum MotionLevel { full, reduced, off }

class MotionPreferenceNotifier extends Notifier<MotionPreference> {
  static const _key = 'runit.motion_preference';

  @override
  MotionPreference build() {
    final saved = ref.watch(sharedPreferencesProvider).getString(_key);
    return MotionPreference.values.firstWhere(
      (p) => p.name == saved,
      orElse: () => MotionPreference.system,
    );
  }

  Future<void> select(MotionPreference preference) async {
    state = preference;
    await ref.read(sharedPreferencesProvider).setString(_key, preference.name);
  }
}

final motionPreferenceProvider =
    NotifierProvider<MotionPreferenceNotifier, MotionPreference>(
  MotionPreferenceNotifier.new,
);

/// Shared timings and curves. Every animation in the apps should use these,
/// so the whole product moves with one rhythm.
abstract final class MotionTokens {
  static const quick = Duration(milliseconds: 160); // press feedback, toggles
  static const standard = Duration(milliseconds: 320); // most transitions
  static const emphasized = Duration(milliseconds: 560); // hero moments, sheets
  static const slow = Duration(milliseconds: 900); // entrances, reveals
  static const stagger = Duration(milliseconds: 70); // between list items

  /// Material 3 "emphasized decelerate": fast start, long soft landing.
  static const Curve emphasizedCurve = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve standardCurve = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve exitCurve = Cubic(0.3, 0.0, 0.8, 0.15);

  /// Finger down: firm, no wobble.
  static const pressSpring =
      SpringDescription(mass: 1, stiffness: 600, damping: 32);

  /// Finger up: under-damped, so things overshoot and settle with a bounce.
  static const releaseSpring =
      SpringDescription(mass: 1, stiffness: 420, damping: 14);
}

/// Puts the resolved [MotionLevel] into the widget tree.
/// Mounted once in `MaterialApp.builder` via [RunitMotionScope].
class RunitMotion extends InheritedWidget {
  const RunitMotion({super.key, required this.level, required super.child});

  final MotionLevel level;

  static MotionLevel levelOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RunitMotion>()?.level ??
      MotionLevel.full;

  /// Same as [levelOf] without subscribing to changes. Safe outside build,
  /// e.g. while a route is being created.
  static MotionLevel peekLevel(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RunitMotion>()?.level ??
      MotionLevel.full;

  @override
  bool updateShouldNotify(RunitMotion oldWidget) => oldWidget.level != level;
}

/// Resolves the user's preference against the phone setting and exposes it.
class RunitMotionScope extends ConsumerWidget {
  const RunitMotionScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preference = ref.watch(motionPreferenceProvider);
    final phoneSaysReduce = MediaQuery.disableAnimationsOf(context);

    final level = switch (preference) {
      MotionPreference.system =>
        phoneSaysReduce ? MotionLevel.reduced : MotionLevel.full,
      MotionPreference.full => MotionLevel.full,
      MotionPreference.reduced => MotionLevel.reduced,
      MotionPreference.off => MotionLevel.off,
    };

    return RunitMotion(level: level, child: child);
  }
}

/// The one question every animated widget asks:
///
///   final motion = Motion.of(context);
///   duration: motion.essential(MotionTokens.standard)
///   if (motion.decorative) ...start the idle loop...
///
/// * **essential** motion explains a change (status moved, sheet opened).
///   Full → as designed, Reduced → shorter, Off → instant.
/// * **decorative** motion is delight (idle loops, parallax, confetti).
///   Only runs on Full.
@immutable
class Motion {
  const Motion(this.level);

  final MotionLevel level;

  static Motion of(BuildContext context) => Motion(RunitMotion.levelOf(context));

  bool get isFull => level == MotionLevel.full;
  bool get isOff => level == MotionLevel.off;
  bool get decorative => isFull;

  Duration essential(Duration designed) => switch (level) {
        MotionLevel.full => designed,
        MotionLevel.reduced => designed * 0.6,
        MotionLevel.off => Duration.zero,
      };

  Duration decorativeDuration(Duration designed) =>
      decorative ? designed : Duration.zero;
}
