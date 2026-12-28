import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:runit_core/runit_core.dart';

import 'home/user_account_screen.dart';
import 'home/user_home_screen.dart';
import 'home/user_shell.dart';
import 'market/checkout_screen.dart';
import 'market/item_detail_screen.dart';
import 'market/market_screen.dart';
import 'market/shop_screen.dart';
import 'orders/map_picker_screen.dart';
import 'orders/new_order_screen.dart';
import 'orders/order_tracking_screen.dart';
import 'orders/orders_list_screen.dart';

abstract final class UserRoutes {
  static const splash = '/';
  static const welcome = '/welcome';
  static const auth = '/auth';
  static const verifyEmail = '/verify-email';
  static const resetPassword = '/reset-password';
  static const motionSettings = '/settings/animations';

  // Tabs (inside the pill nav).
  static const home = '/home';
  static const market = '/market';
  static const orders = '/orders';
  static const account = '/account';

  // Full-screen pages above the tabs.
  static const newOrder = '/new-order';
  static const pickLocation = '/pick-location';
  static const track = '/track';
  static const switchCampus = '/switch-campus';
  static const item = '/item';
  static const store = '/store';
  static const cart = '/cart';

  static String itemFor(String id) => '$item/$id';
  static String storeFor(String id) => '$store/$id';

  static String newOrderFor(OrderCategory c) => '$newOrder?category=${c.name}';
  static String order(String id) => '$track/$id';

  /// Reachable while signed out.
  static const public = {welcome, auth, verifyEmail, resetPassword, motionSettings};

  static String verifyEmailFor(String email) =>
      Uri(path: verifyEmail, queryParameters: {'email': email}).toString();

  static String authFor(AuthMode mode) =>
      '$auth?mode=${mode == AuthMode.signUp ? 'signup' : 'signin'}';
}

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final userRouterProvider = Provider<GoRouter>((ref) {
  bool signedIn() =>
      ref.read(supabaseReadyProvider) && ref.read(authRepositoryProvider).session != null;

  void openOrder(BuildContext context, RunitOrder o, MorphOrigin? origin) =>
      context.push(UserRoutes.order(o.id), extra: origin);

  void openItem(BuildContext context, ShopItem item, MorphOrigin? origin) =>
      context.push(UserRoutes.itemFor(item.id), extra: ItemRouteArgs(item: item, origin: origin));

  void openShop(BuildContext context, String shopId, MorphOrigin? origin) =>
      context.push(UserRoutes.storeFor(shopId), extra: origin);

  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: UserRoutes.splash,
    refreshListenable: ref.watch(authRefreshProvider),
    redirect: (context, state) {
      final location = state.matchedLocation;
      if (location == UserRoutes.splash) return null;
      if (!signedIn()) {
        return UserRoutes.public.contains(location) ? null : UserRoutes.welcome;
      }
      // Signed in: skip the welcome screen. (The auth screen navigates on its
      // own after its success animation, so it isn't redirected here.)
      if (location == UserRoutes.welcome) return UserRoutes.home;
      return null;
    },
    routes: [
      GoRoute(
        path: UserRoutes.splash,
        builder: (context, state) => RunitSplashScreen(
          onDone: () => context.go(UserRoutes.home),
        ),
      ),
      GoRoute(
        path: UserRoutes.welcome,
        builder: (context, state) => RunitWelcomeScreen(
          eyebrow: 'Student runners, live on campus',
          title: 'Anything on campus,\nat your door.',
          subtitle:
              'Food, groceries, gas refills, pickup & drop — a student runner '
              'brings it to your hall or hostel. Pay cash when it arrives.',
          primaryLabel: 'Get started',
          onPrimary: (origin) =>
              context.push(UserRoutes.authFor(AuthMode.signUp), extra: origin),
          secondaryLabel: 'I already have an account',
          onSecondary: (origin) =>
              context.push(UserRoutes.authFor(AuthMode.signIn), extra: origin),
          onOpenSettings: () => context.push(UserRoutes.motionSettings),
        ),
      ),
      GoRoute(
        path: UserRoutes.auth,
        pageBuilder: (context, state) {
          final extra = state.extra;
          return MorphPage<void>(
            key: state.pageKey,
            origin: extra is MorphOrigin ? extra : null,
            child: RunitAuthFlow(
              initialMode: state.uri.queryParameters['mode'] == 'signin'
                  ? AuthMode.signIn
                  : AuthMode.signUp,
              onBack: () => context.pop(),
              onSignedIn: () => context.go(UserRoutes.home),
              onVerifyEmail: (email) => context.push(UserRoutes.verifyEmailFor(email)),
              onResetPassword: () => context.push(UserRoutes.resetPassword),
            ),
          );
        },
      ),
      GoRoute(
        path: UserRoutes.verifyEmail,
        builder: (context, state) => VerifyEmailScreen(
          email: state.uri.queryParameters['email'] ?? '',
          onBack: () => context.pop(),
          onVerified: () => context.go(UserRoutes.home),
        ),
      ),
      GoRoute(
        path: UserRoutes.resetPassword,
        builder: (context, state) => PasswordResetScreen(
          onBack: () => context.pop(),
          onDone: () => context.go(UserRoutes.home),
        ),
      ),

      // ── Tabs ──────────────────────────────────────────────────────────────
      StatefulShellRoute(
        builder: (context, state, shell) => shell,
        navigatorContainerBuilder: (context, shell, children) =>
            UserShell(shell: shell, children: children),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: UserRoutes.home,
              builder: (context, state) => Consumer(
                builder: (context, ref, _) {
                  final profile = ref.watch(myProfileProvider).value;
                  if (profile == null) return const SizedBox.shrink();
                  return UserHomeScreen(
                    profile: profile,
                    onNewOrder: (c) => context.push(UserRoutes.newOrderFor(c)),
                    onOpenOrder: (o, origin) => openOrder(context, o, origin),
                    onOpenAccount: () => context.go(UserRoutes.account),
                    onOpenMarket: () => context.go(UserRoutes.market),
                    onOpenItem: (item, origin) => openItem(context, item, origin),
                  );
                },
              ),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: UserRoutes.market,
              builder: (context, state) => MarketScreen(
                onOpenItem: (item, origin) => openItem(context, item, origin),
                onOpenShop: (id, origin) => openShop(context, id, origin),
                onOpenCart: () => context.push(UserRoutes.cart),
              ),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: UserRoutes.orders,
              builder: (context, state) => OrdersListScreen(
                onOpen: (o, origin) => openOrder(context, o, origin),
              ),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: UserRoutes.account,
              builder: (context, state) => UserAccountScreen(
                onOpenAnimations: () => context.push(UserRoutes.motionSettings),
                onSwitchCampus: () => context.push(UserRoutes.switchCampus),
              ),
            ),
          ]),
        ],
      ),

      // ── Full-screen pages ─────────────────────────────────────────────────
      GoRoute(
        path: UserRoutes.newOrder,
        parentNavigatorKey: _rootKey,
        builder: (context, state) => NewOrderScreen(
          initialCategory: switch (OrderCategory.parse(state.uri.queryParameters['category'])) {
            OrderCategory.shop => OrderCategory.groceries,
            final c => c,
          },
          onBack: () => context.pop(),
          onPickLocation: (request) =>
              context.push<PickedLocation>(UserRoutes.pickLocation, extra: request),
          // Replace the form with the tracking screen.
          onPlaced: (order) => context.pushReplacement(UserRoutes.order(order.id)),
        ),
      ),
      GoRoute(
        path: UserRoutes.pickLocation,
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) => RunitTransitionPage<PickedLocation>(
          key: state.pageKey,
          kind: RunitTransition.slideUp,
          child: MapPickerScreen(
            request: state.extra is MapPickRequest
                ? state.extra! as MapPickRequest
                : const MapPickRequest(title: 'Search a place', lat: 5.115788, lng: -1.290810),
          ),
        ),
      ),
      GoRoute(
        path: '${UserRoutes.track}/:id',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) {
          final extra = state.extra;
          final child = OrderTrackingScreen(
            orderId: state.pathParameters['id']!,
            onClose: () => context.canPop() ? context.pop() : context.go(UserRoutes.orders),
          );
          // Grows out of the tapped order card; slides in otherwise.
          if (extra is MorphOrigin) return MorphPage<void>(key: state.pageKey, origin: extra, child: child);
          // From a shop card: the cover and logo fly up (Hero) while the page
          // fades in behind them and its sheet rises.
          return CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 520),
            reverseTransitionDuration: const Duration(milliseconds: 420),
            child: child,
            transitionsBuilder: (context, animation, secondary, child) => FadeTransition(
              opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.6, curve: Curves.easeOut)),
              child: child,
            ),
          );
        },
      ),
      // ── Marketplace ───────────────────────────────────────────────────────
      GoRoute(
        path: '${UserRoutes.item}/:id',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) {
          final args = state.extra is ItemRouteArgs ? state.extra! as ItemRouteArgs : const ItemRouteArgs();
          final child = ItemDetailScreen(
            itemId: state.pathParameters['id']!,
            initial: args.item,
            onClose: () => context.canPop() ? context.pop() : context.go(UserRoutes.market),
            onOpenShop: (id) => context.push(UserRoutes.storeFor(id)),
            onOpenCart: () => context.push(UserRoutes.cart),
          );
          // "View more" grows into this page; it shrinks back on close.
          return args.origin != null
              ? MorphPage<void>(key: state.pageKey, origin: args.origin, child: child)
              : RunitTransitionPage<void>(key: state.pageKey, kind: RunitTransition.fadeScale, child: child);
        },
      ),
      GoRoute(
        path: '${UserRoutes.store}/:id',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) {
          final extra = state.extra;
          final child = ShopScreen(
            shopId: state.pathParameters['id']!,
            onClose: () => context.canPop() ? context.pop() : context.go(UserRoutes.market),
            onOpenItem: (item, origin) => openItem(context, item, origin),
            onOpenCart: () => context.push(UserRoutes.cart),
          );
          if (extra is MorphOrigin) return MorphPage<void>(key: state.pageKey, origin: extra, child: child);
          // From a shop card: the cover and logo fly up (Hero) while the page
          // fades in behind them and its sheet rises.
          return CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 520),
            reverseTransitionDuration: const Duration(milliseconds: 420),
            child: child,
            transitionsBuilder: (context, animation, secondary, child) => FadeTransition(
              opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.6, curve: Curves.easeOut)),
              child: child,
            ),
          );
        },
      ),
      GoRoute(
        path: UserRoutes.cart,
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) => RunitTransitionPage<void>(
          key: state.pageKey,
          kind: RunitTransition.slideUp,
          child: CheckoutScreen(
            onClose: () => context.pop(),
            onBrowse: () => context.canPop() ? context.pop() : context.go(UserRoutes.market),
            onPickLocation: (request) => context.push<PickedLocation>(UserRoutes.pickLocation, extra: request),
            // Swap the cart for the live tracking screen.
            onPlaced: (order) => context.pushReplacement(UserRoutes.order(order.id)),
          ),
        ),
      ),
      GoRoute(
        path: UserRoutes.switchCampus,
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) => RunitTransitionPage<void>(
          key: state.pageKey,
          kind: RunitTransition.slideUp,
          child: Consumer(
            builder: (context, ref, _) => CampusPickerScreen(
              title: 'Switch your\ncampus',
              subtitle: 'Orders, runners and prices follow your home campus.',
              onPicked: (campus) async {
                final p = ref.read(myProfileProvider).value;
                if (p == null) return;
                await ref.read(runitRepositoryProvider).setHomeCampus(p.id, campus.id);
                await Future<void>.delayed(const Duration(milliseconds: 900));
                ref.invalidate(myProfileProvider);
                if (context.mounted) context.pop();
              },
            ),
          ),
        ),
      ),
      GoRoute(
        path: UserRoutes.motionSettings,
        parentNavigatorKey: _rootKey,
        builder: (context, state) => const MotionSettingsScreen(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
