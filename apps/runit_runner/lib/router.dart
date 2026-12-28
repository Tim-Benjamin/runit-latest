import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:runit_core/runit_core.dart';

import 'runner/active_delivery_screen.dart';
import 'runner/earnings_screen.dart';
import 'runner/ringing_screen.dart';
import 'runner/runner_account_screen.dart';
import 'runner/runner_gate.dart';
import 'runner/runner_home_screen.dart';

abstract final class RunnerRoutes {
  static const splash = '/';
  static const welcome = '/welcome';
  static const auth = '/auth';
  static const verifyEmail = '/verify-email';
  static const resetPassword = '/reset-password';
  static const motionSettings = '/settings/animations';

  // Tabs.
  static const home = '/home';
  static const earnings = '/earnings';
  static const account = '/account';

  // Full-screen.
  static const ring = '/ring';
  static const delivery = '/delivery';

  static String ringFor(String orderId) => '$ring/$orderId';
  static String deliveryFor(String orderId) => '$delivery/$orderId';

  /// Reachable while signed out.
  static const public = {welcome, auth, verifyEmail, resetPassword, motionSettings};

  static String verifyEmailFor(String email) =>
      Uri(path: verifyEmail, queryParameters: {'email': email}).toString();

  static String authFor(AuthMode mode) =>
      '$auth?mode=${mode == AuthMode.signUp ? 'signup' : 'signin'}';
}

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Tab pages need the active runner profile; the shell only shows tabs once
/// it exists, so this is just a typed read.
Widget _withRunner(Widget Function(RunnerProfile runner) build) => Consumer(
      builder: (context, ref, _) {
        final r = ref.watch(myRunnerProfileProvider).value;
        return r == null ? const SizedBox.shrink() : build(r);
      },
    );

final runnerRouterProvider = Provider<GoRouter>((ref) {
  bool signedIn() =>
      ref.read(supabaseReadyProvider) && ref.read(authRepositoryProvider).session != null;

  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: RunnerRoutes.splash,
    refreshListenable: ref.watch(authRefreshProvider),
    redirect: (context, state) {
      final location = state.matchedLocation;
      if (location == RunnerRoutes.splash) return null;
      if (!signedIn()) {
        return RunnerRoutes.public.contains(location) ? null : RunnerRoutes.welcome;
      }
      // Signed in: skip the welcome screen. (The auth screen navigates on its
      // own after its success animation, so it isn't redirected here.)
      if (location == RunnerRoutes.welcome) return RunnerRoutes.home;
      return null;
    },
    routes: [
      GoRoute(
        path: RunnerRoutes.splash,
        builder: (context, state) => RunitSplashScreen(
          suffix: 'Runner',
          tagline: 'Earn on your own time.',
          onDone: () => context.go(RunnerRoutes.home),
        ),
      ),
      GoRoute(
        path: RunnerRoutes.welcome,
        builder: (context, state) => RunitWelcomeScreen(
          wordmarkSuffix: 'Runner',
          eyebrow: 'Orders waiting near you',
          title: 'Earn between\nlectures.',
          subtitle:
              'Go online when you are free, get rung for orders close to you, '
              'and get paid in cash on every delivery.',
          primaryLabel: 'Become a runner',
          onPrimary: (origin) =>
              context.push(RunnerRoutes.authFor(AuthMode.signUp), extra: origin),
          secondaryLabel: 'Sign in',
          onSecondary: (origin) =>
              context.push(RunnerRoutes.authFor(AuthMode.signIn), extra: origin),
          onOpenSettings: () => context.push(RunnerRoutes.motionSettings),
        ),
      ),
      GoRoute(
        path: RunnerRoutes.auth,
        pageBuilder: (context, state) {
          final extra = state.extra;
          return MorphPage<void>(
            key: state.pageKey,
            origin: extra is MorphOrigin ? extra : null,
            child: RunitAuthFlow(
              initialMode: state.uri.queryParameters['mode'] == 'signin'
                  ? AuthMode.signIn
                  : AuthMode.signUp,
              signUpTitle: 'Become a\nrunner',
              signUpSubtitle: 'Create your account first. Your runner details come next.',
              onBack: () => context.pop(),
              onSignedIn: () => context.go(RunnerRoutes.home),
              onVerifyEmail: (email) => context.push(RunnerRoutes.verifyEmailFor(email)),
              onResetPassword: () => context.push(RunnerRoutes.resetPassword),
            ),
          );
        },
      ),
      GoRoute(
        path: RunnerRoutes.verifyEmail,
        builder: (context, state) => VerifyEmailScreen(
          email: state.uri.queryParameters['email'] ?? '',
          onBack: () => context.pop(),
          onVerified: () => context.go(RunnerRoutes.home),
        ),
      ),
      GoRoute(
        path: RunnerRoutes.resetPassword,
        builder: (context, state) => PasswordResetScreen(
          onBack: () => context.pop(),
          onDone: () => context.go(RunnerRoutes.home),
        ),
      ),

      // ── Tabs ──────────────────────────────────────────────────────────────
      StatefulShellRoute(
        builder: (context, state, shell) => shell,
        navigatorContainerBuilder: (context, shell, children) =>
            RunnerShell(shell: shell, children: children),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: RunnerRoutes.home,
              builder: (context, state) => _withRunner(
                (r) => RunnerHomeScreen(
                  runner: r,
                  onRing: (offer) => context.push(RunnerRoutes.ringFor(offer.orderId)),
                  onOpenDelivery: (id) => context.push(RunnerRoutes.deliveryFor(id)),
                ),
              ),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RunnerRoutes.earnings,
              builder: (context, state) => EarningsScreen(
                onOpenDelivery: (id) => context.push(RunnerRoutes.deliveryFor(id)),
              ),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: RunnerRoutes.account,
              builder: (context, state) => _withRunner(
                (r) => RunnerAccountScreen(
                  runner: r,
                  onOpenAnimations: () => context.push(RunnerRoutes.motionSettings),
                ),
              ),
            ),
          ]),
        ],
      ),

      // ── Full-screen ───────────────────────────────────────────────────────
      GoRoute(
        path: '${RunnerRoutes.ring}/:orderId',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) => RunitTransitionPage<void>(
          key: state.pageKey,
          kind: RunitTransition.fadeScale,
          child: RingingScreen(
            orderId: state.pathParameters['orderId']!,
            onClose: () => context.canPop() ? context.pop() : context.go(RunnerRoutes.home),
            onAccepted: (id) => context.pushReplacement(RunnerRoutes.deliveryFor(id)),
          ),
        ),
      ),
      GoRoute(
        path: '${RunnerRoutes.delivery}/:id',
        parentNavigatorKey: _rootKey,
        builder: (context, state) => ActiveDeliveryScreen(
          orderId: state.pathParameters['id']!,
          onDone: () => context.canPop() ? context.pop() : context.go(RunnerRoutes.home),
        ),
      ),
      GoRoute(
        path: RunnerRoutes.motionSettings,
        parentNavigatorKey: _rootKey,
        builder: (context, state) => const MotionSettingsScreen(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
