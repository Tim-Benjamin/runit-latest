import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'config/app_kind.dart';
import 'config/env.dart';
import 'services/push.dart';

/// Single entry point for both apps:
///
///   Future<void> main() => runRunit(kind: AppKind.user, app: const RunitUserApp());
///
/// Loads preferences, connects Supabase (if configured) and starts the app
/// inside a Riverpod [ProviderScope].
Future<void> runRunit({required AppKind kind, required Widget app}) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Many Android phones run apps at 60 Hz unless asked. Ask for the panel's
  // highest rate (90/120 Hz) so scrolling and transitions match the screen.
  // (Flutter then draws one frame per refresh. iPhones with ProMotion and
  // LTPO panels manage this themselves.)
  if (defaultTargetPlatform == TargetPlatform.android) {
    try {
      await FlutterDisplayMode.setHighRefreshRate();
    } catch (e) {
      if (kDebugMode) debugPrint('[RunIt] high refresh rate not available: $e');
    }
  }

  // Draw behind the status and navigation bars; screens handle their own insets.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final prefs = await SharedPreferences.getInstance();

  var supabaseReady = false;
  if (Env.hasSupabase) {
    try {
      await Supabase.initialize(
        url: Env.supabaseUrl,
        publishableKey: Env.supabasePublishableKey,
        debug: kDebugMode && !Env.isProd,
      );
      supabaseReady = true;
    } catch (error, stack) {
      debugPrint('[RunIt] Supabase failed to initialise: $error');
      debugPrintStack(stackTrace: stack);
    }
  } else {
    debugPrint(
      '[RunIt] SUPABASE_URL / SUPABASE_PUBLISHABLE_KEY are empty — running '
      'without a backend. Fill in env.json and run with '
      '--dart-define-from-file=../../env.json',
    );
  }

  // Push notifications (skipped quietly until Firebase is set up).
  await RunitPush.init(kind);

  runApp(
    ProviderScope(
      overrides: [
        appKindProvider.overrideWithValue(kind),
        sharedPreferencesProvider.overrideWithValue(prefs),
        supabaseReadyProvider.overrideWithValue(supabaseReady),
      ],
      child: app,
    ),
  );
}
