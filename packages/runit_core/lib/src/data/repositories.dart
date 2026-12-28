import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_kind.dart';
import '../config/env.dart';
import '../widgets/runit_button.dart' show ActionCancelled;
import 'models.dart';

enum SignUpOutcome {
  /// Account created and signed in.
  signedIn,

  /// Account created; Supabase sent a confirmation email first.
  confirmEmail,
}

/// Sign-up, sign-in and sign-out. Thin wrapper over Supabase Auth.
class AuthRepository {
  AuthRepository(this._auth);

  final GoTrueClient _auth;

  Session? get session => _auth.currentSession;
  String? get userId => _auth.currentUser?.id;
  Stream<AuthState> get changes => _auth.onAuthStateChange;

  Future<SignUpOutcome> signUp({
    required String name,
    required String email,
    required String password,
    required AppKind app,
  }) async {
    final res = await _auth.signUp(
      email: email,
      password: password,
      // Read by public.handle_new_user() to fill in the profile.
      data: {'full_name': name, 'app': app.name},
    );
    return res.session != null ? SignUpOutcome.signedIn : SignUpOutcome.confirmEmail;
  }

  Future<void> signIn({required String email, required String password}) async {
    await _auth.signInWithPassword(email: email, password: password);
  }

  // ── Google (native account picker on Android) ──────────────────────────
  static Future<void>? _googleReady;

  /// Shows Google's account picker, then exchanges the ID token with
  /// Supabase. Throws [ActionCancelled] if the user backs out.
  Future<void> signInWithGoogle() async {
    const webClientId = Env.googleWebClientId;
    if (webClientId.isEmpty) {
      throw StateError(
        'Google sign-in isn’t set up yet. Add GOOGLE_WEB_CLIENT_ID to env.json.',
      );
    }
    final google = GoogleSignIn.instance;
    await (_googleReady ??= google.initialize(serverClientId: webClientId));

    final GoogleSignInAccount account;
    try {
      account = await google.authenticate(scopeHint: const ['email', 'profile']);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw const ActionCancelled();
      rethrow;
    }

    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw StateError('Google didn’t return an ID token. Check the Web client ID.');
    }

    // The access token is optional for Supabase; fetch it only if Google
    // can give it without another prompt.
    String? accessToken;
    try {
      final grant = await account.authorizationClient
          .authorizationForScopes(const ['email', 'profile']);
      accessToken = grant?.accessToken;
    } catch (_) {}

    await _auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: accessToken,
    );
  }

  // ── Email codes (6 digits, typed in the app, no links needed) ──────────
  /// Confirms a new account with the code from the "Confirm signup" email.
  Future<void> verifySignUpCode({required String email, required String code}) async {
    await _auth.verifyOTP(email: email, token: code, type: OtpType.email);
  }

  Future<void> resendSignUpCode(String email) async {
    await _auth.resend(email: email, type: OtpType.signup);
  }

  /// Sends the "Reset password" email with a code.
  Future<void> sendPasswordResetCode(String email) =>
      _auth.resetPasswordForEmail(email);

  /// Verifies the reset code (this signs the user in), then sets the new password.
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    await _auth.verifyOTP(email: email, token: code, type: OtpType.recovery);
    await _auth.updateUser(UserAttributes(password: newPassword));
  }

  Future<void> signOut() async {
    if (_googleReady != null) {
      try {
        await GoogleSignIn.instance.signOut(); // next time, show the picker again
      } catch (_) {}
    }
    await _auth.signOut();
  }
}

/// Reads and writes the RunIt tables. Every call is still checked by
/// row-level security on the server.
class RunitRepository {
  RunitRepository(this._db);

  final SupabaseClient _db;

  // ── Profiles ──
  Future<Profile?> profile(String userId) async {
    final row = await _db.from('profiles').select().eq('id', userId).maybeSingle();
    return row == null ? null : Profile.fromJson(row);
  }

  Future<void> setHomeCampus(String userId, String campusId) async {
    await _db.from('profiles').update({'campus_id': campusId}).eq('id', userId);
  }

  Future<void> updateProfile(String userId, {String? fullName, String? phone}) async {
    await _db.from('profiles').update({
      if (fullName != null) 'full_name': fullName.trim(),
      if (phone != null)
        'phone': phone.replaceAll(RegExp(r'[^\d+]'), '').isEmpty
            ? null
            : phone.replaceAll(RegExp(r'[^\d+]'), ''),
    }).eq('id', userId);
  }

  // ── Campuses ──
  Future<List<Campus>> campuses() async {
    final rows = await _db
        .from('campuses')
        .select(Campus.columns)
        .neq('status', 'paused')
        .order('name');
    return rows.map(Campus.fromJson).toList()
      ..sort((a, b) => (b.isLive ? 1 : 0) - (a.isLive ? 1 : 0));
  }

  Future<void> joinWaitlist(String userId, String campusId) async {
    try {
      await _db.from('campus_waitlist').insert({'user_id': userId, 'campus_id': campusId});
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow; // already on the list
    }
  }

  // ── Runners ──
  Future<RunnerProfile?> runnerProfile(String userId) async {
    final row =
        await _db.from('runner_profiles').select().eq('id', userId).maybeSingle();
    return row == null ? null : RunnerProfile.fromJson(row);
  }

  Future<RunnerProfile> submitRunnerApplication({
    required String campusId,
    required DeliveryMethod method,
    required String momoNumber,
    String? momoName,
    String? studentId,
    String? phone,
  }) async {
    final row = await _db.rpc<dynamic>('submit_runner_application', params: {
      'p_campus_id': campusId,
      'p_delivery_method': method.name,
      'p_momo_number': momoNumber,
      'p_momo_name': momoName,
      'p_student_id': studentId,
      'p_phone': phone,
    });
    return RunnerProfile.fromJson(Map<String, dynamic>.from(row as Map));
  }

  Future<bool> setOnline(bool online) async {
    final result = await _db.rpc<dynamic>('set_runner_online', params: {'p_online': online});
    return result == true;
  }

  /// Calls [onChange] whenever this runner's row changes (e.g. approval).
  RealtimeChannel watchRunnerProfile(String userId, void Function() onChange) {
    return _db
        .channel('runner-profile-$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'runner_profiles',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: userId,
          ),
          callback: (_) => onChange(),
        )
        .subscribe();
  }

  Future<void> unsubscribe(RealtimeChannel channel) => _db.removeChannel(channel);
}
