import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which app is running. Shared code uses this to adapt copy and behaviour
/// (e.g. only the runner app ever asks for background location).
enum AppKind {
  user,
  runner;

  String get displayName => switch (this) {
        AppKind.user => 'RunIt',
        AppKind.runner => 'RunIt Runner',
      };
}

/// Overridden in [runRunit]. Reading it anywhere else throws on purpose.
final appKindProvider = Provider<AppKind>(
  (ref) => throw UnimplementedError('appKindProvider is set in runRunit()'),
);

/// Overridden in [runRunit] with an already-loaded instance, so reads are sync.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) =>
      throw UnimplementedError('sharedPreferencesProvider is set in runRunit()'),
);

/// True when Supabase initialised successfully at startup.
final supabaseReadyProvider = Provider<bool>((ref) => false);
