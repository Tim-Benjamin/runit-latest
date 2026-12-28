import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Turns any error into one short sentence a student would understand.
String friendlyError(Object error) {
  if (error is AuthRetryableFetchException) {
    return "Can't reach RunIt. Check your internet and try again.";
  }
  if (error is AuthException) {
    return switch (error.code) {
      'invalid_credentials' => 'Wrong email or password.',
      'email_not_confirmed' => 'Confirm your email first. Check your inbox.',
      'user_already_exists' || 'email_exists' =>
        'An account with that email already exists. Sign in instead.',
      'weak_password' => 'Choose a stronger password.',
      'over_email_send_rate_limit' || 'over_request_rate_limit' =>
        'Too many tries. Wait a minute and try again.',
      'signup_disabled' => 'Sign-ups are paused right now.',
      'otp_expired' => 'That code is wrong or has expired. Check the latest email, or resend.',
      'same_password' => 'Pick a password different from your old one.',
      'provider_disabled' => 'Google sign-in isn’t switched on in Supabase yet.',
      _ => error.message,
    };
  }
  if (error is GoogleSignInException) {
    return switch (error.code) {
      GoogleSignInExceptionCode.clientConfigurationError =>
        'Google sign-in isn’t configured for this app yet (check the SHA-1 and client IDs).',
      GoogleSignInExceptionCode.providerConfigurationError =>
        'Google Play services aren’t available on this phone.',
      GoogleSignInExceptionCode.uiUnavailable =>
        'Couldn’t open Google sign-in. Try again.',
      _ => 'Google sign-in didn’t finish. Try again.',
    };
  }
  if (error is PostgrestException) {
    // Our database functions raise readable messages; pass them through.
    return error.message;
  }
  if (error is FunctionException) {
    // Our Edge Functions answer {"error": "readable message"}.
    final details = error.details;
    if (details is Map && details['error'] is String) return details['error'] as String;
    return "Couldn't reach the payment service. Try again.";
  }
  if (error is StateError) return error.message;

  final text = error.toString();
  if (text.contains('SocketException') || text.contains('ClientException')) {
    return "Can't reach RunIt. Check your internet and try again.";
  }
  return 'Something went wrong. Please try again.';
}
