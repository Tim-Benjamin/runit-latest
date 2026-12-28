import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_kind.dart';
import 'models.dart';
import 'order_models.dart';
import 'orders_repository.dart';
import 'engage.dart';
import 'places.dart';
import 'wallet.dart';
import 'repositories.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    throw StateError('Supabase is not configured. Fill in env.json.');
  }
  return AuthRepository(Supabase.instance.client.auth);
});

final runitRepositoryProvider = Provider<RunitRepository>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    throw StateError('Supabase is not configured. Fill in env.json.');
  }
  return RunitRepository(Supabase.instance.client);
});

/// Current session; emits on sign-in, sign-out and token refresh.
final authSessionProvider = StreamProvider<Session?>((ref) {
  if (!ref.watch(supabaseReadyProvider)) return Stream.value(null);
  final auth = ref.watch(authRepositoryProvider);
  return auth.changes.map((event) => event.session);
});

/// Signed-in user id (null when signed out). Changes only on sign-in/out.
final currentUserIdProvider = Provider<String?>((ref) {
  final fromStream = ref.watch(authSessionProvider.select((s) => s.value?.user.id));
  if (fromStream != null) return fromStream;
  if (!ref.watch(supabaseReadyProvider)) return null;
  return ref.read(authRepositoryProvider).userId;
});

final myProfileProvider = FutureProvider<Profile?>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return null;
  return ref.watch(runitRepositoryProvider).profile(uid);
});

final myRunnerProfileProvider = FutureProvider<RunnerProfile?>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return null;
  return ref.watch(runitRepositoryProvider).runnerProfile(uid);
});

final campusesProvider = FutureProvider<List<Campus>>((ref) async {
  return ref.watch(runitRepositoryProvider).campuses();
});

/// The signed-in user's home campus, if they've picked one.
final myCampusProvider = FutureProvider<Campus?>((ref) async {
  // Subscribe to both before awaiting anything.
  final profileFuture = ref.watch(myProfileProvider.future);
  final campusesFuture = ref.watch(campusesProvider.future);
  final id = (await profileFuture)?.campusId;
  if (id == null) return null;
  final all = await campusesFuture;
  for (final c in all) {
    if (c.id == id) return c;
  }
  return null;
});

/// Pokes go_router to re-run its redirect when auth state changes.
class AuthRefreshListenable extends ChangeNotifier {
  AuthRefreshListenable(Stream<Object?> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<Object?> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final authRefreshProvider = Provider<Listenable>((ref) {
  if (!ref.watch(supabaseReadyProvider)) return ChangeNotifier();
  final listenable =
      AuthRefreshListenable(ref.watch(authRepositoryProvider).changes);
  ref.onDispose(listenable.dispose);
  return listenable;
});

// ════════════════════════════════════════════════════════════════════════════
// Orders
// ════════════════════════════════════════════════════════════════════════════
final ordersRepositoryProvider = Provider<OrdersRepository>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    throw StateError('Supabase is not configured. Fill in env.json.');
  }
  return OrdersRepository(Supabase.instance.client);
});

/// One order, live.
final orderProvider = StreamProvider.autoDispose.family<RunitOrder?, String>((ref, id) {
  return ref.watch(ordersRepositoryProvider).watchOrder(id);
});

/// An order's timeline, live.
final orderEventsProvider = StreamProvider.autoDispose.family<List<OrderEvent>, String>((ref, id) {
  return ref.watch(ordersRepositoryProvider).watchEvents(id);
});

/// The other person on an order (runner for customers, customer for runners).
final orderContactProvider = FutureProvider.autoDispose.family<OrderContact?, String>((ref, id) {
  return ref.watch(ordersRepositoryProvider).contact(id);
});

/// Pickup & drop: phone numbers at either end.
final parcelPhonesProvider = FutureProvider.autoDispose.family<ParcelPhones?, String>((ref, id) {
  return ref.watch(ordersRepositoryProvider).parcelPhones(id);
});

/// Customer: the rating I gave an order (null = not yet).
final orderRatingProvider = FutureProvider.autoDispose.family<OrderRating?, String>((ref, id) {
  return ref.watch(ordersRepositoryProvider).rating(id);
});

/// Customer: my orders, newest first, live.
final myOrdersProvider = StreamProvider.autoDispose<List<RunitOrder>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(ordersRepositoryProvider).watchMyOrders(uid);
});

/// Runner: offers addressed to me, live.
final myOffersProvider = StreamProvider.autoDispose<List<OrderOffer>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(ordersRepositoryProvider).watchMyOffers(uid);
});

/// Runner: deliveries I've carried, live (earnings tab).
final myDeliveriesProvider = StreamProvider.autoDispose<List<RunitOrder>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(ordersRepositoryProvider).watchMyDeliveries(uid);
});

/// Runner: orders on a campus I can see (open feed + my own), live.
final campusOrdersProvider =
    StreamProvider.autoDispose.family<List<RunitOrder>, String>((ref, campusId) {
  return ref.watch(ordersRepositoryProvider).watchCampusOrders(campusId);
});

/// Customer: the live position of the runner on [runnerId] (null until the
/// first report, and again once the delivery ends).
final runnerLocationProvider =
    StreamProvider.autoDispose.family<RunnerLocation?, String>((ref, runnerId) {
  return ref.watch(ordersRepositoryProvider).watchRunnerLocation(runnerId);
});

// ════════════════════════════════════════════════════════════════════════════
// Places
// ════════════════════════════════════════════════════════════════════════════
final placesRepositoryProvider = Provider<PlacesRepository>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    throw StateError('Supabase is not configured. Fill in env.json.');
  }
  return PlacesRepository(Supabase.instance.client, ref.watch(sharedPreferencesProvider));
});

/// The customer's saved places (Home, Hall, …).
final savedPlacesProvider = FutureProvider.autoDispose<List<SavedPlace>>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return Future.value(const []);
  return ref.watch(placesRepositoryProvider).savedPlaces();
});

// ════════════════════════════════════════════════════════════════════════════
// Wallet (runners)
// ════════════════════════════════════════════════════════════════════════════
final walletRepositoryProvider = Provider<WalletRepository>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    throw StateError('Supabase is not configured. Fill in env.json.');
  }
  return WalletRepository(Supabase.instance.client);
});

/// My commission ledger, newest first, live.
final myLedgerProvider = StreamProvider.autoDispose<List<LedgerEntry>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const []);
  return ref.watch(walletRepositoryProvider).watchLedger(uid);
});

/// What I owe vs my campus limit, live.
final myWalletProvider = Provider.autoDispose<AsyncValue<Wallet>>((ref) {
  final ledger = ref.watch(myLedgerProvider);
  final runner = ref.watch(myRunnerProfileProvider).value;
  final campuses = ref.watch(campusesProvider).value ?? const [];
  final limit = campuses.where((c) => c.id == runner?.campusId).firstOrNull?.debtLimit ?? 50;
  return ledger.whenData(
    (rows) => Wallet(owed: rows.fold<double>(0, (sum, e) => sum + e.amount), limit: limit),
  );
});

// ════════════════════════════════════════════════════════════════════════════
// Statuses + announcements
// ════════════════════════════════════════════════════════════════════════════
String _appName(Ref ref) => ref.watch(appKindProvider) == AppKind.runner ? 'runner' : 'user';

final storiesRepositoryProvider = Provider<StoriesRepository>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    throw StateError('Supabase is not configured. Fill in env.json.');
  }
  return StoriesRepository(Supabase.instance.client);
});

/// Status rings for this app, refreshed when admins post or remove one.
final storyFeedProvider = FutureProvider.autoDispose<List<StoryRing>>((ref) async {
  if (ref.watch(currentUserIdProvider) == null) return const [];
  ref.watch(myProfileProvider.select((p) => p.value?.campusId));
  final app = _appName(ref);
  final db = Supabase.instance.client;
  final channel = db
      .channel('stories-feed-${DateTime.now().microsecondsSinceEpoch}')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'stories', callback: (_) => ref.invalidateSelf())
      .subscribe();
  ref.onDispose(() => db.removeChannel(channel));
  return ref.watch(storiesRepositoryProvider).feed(app);
});

final announcementsRepositoryProvider = Provider<AnnouncementsRepository>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    throw StateError('Supabase is not configured. Fill in env.json.');
  }
  return AnnouncementsRepository(Supabase.instance.client, ref.watch(sharedPreferencesProvider));
});

final announcementsProvider = StreamProvider.autoDispose<List<Announcement>>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return Stream.value(const []);
  ref.watch(myProfileProvider.select((p) => p.value?.campusId));
  return ref.watch(announcementsRepositoryProvider).watch(_appName(ref));
});
