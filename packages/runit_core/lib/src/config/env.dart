/// Build-time configuration, injected with:
///
///   flutter run --dart-define-from-file=../../env.json
///
/// Never hard-code keys in Dart files. `env.json` is git-ignored;
/// `env.example.json` at the repo root shows the expected shape.
abstract final class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// The *publishable* key (Supabase dashboard → Project Settings → API Keys).
  /// Safe to ship in the app; row-level security is what protects the data.
  static const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Google Cloud **Web** OAuth client ID (also pasted into Supabase's Google
  /// provider). Android sign-in uses it as the "server client ID".
  static const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// 'dev' or 'prod'.
  static const appEnv = String.fromEnvironment('APP_ENV', defaultValue: 'dev');

  static bool get hasSupabase =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  static bool get isProd => appEnv == 'prod';
}
