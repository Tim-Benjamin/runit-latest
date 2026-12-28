import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_kind.dart';
import '../data/providers.dart';

/// A notification the person tapped (or a ring that opened full-screen).
@immutable
class PushTap {
  const PushTap({required this.kind, required this.orderId});

  final String kind;
  final String orderId;

  bool get isRing => kind == 'ring';
}

/// Push notifications for both apps.
///
/// * Order updates arrive as normal notifications on the "orders" channel.
/// * Runner rings arrive as data-only messages; we turn them into a
///   full-screen, insistent, ringing notification that shows over the lock
///   screen (like an incoming call) and opens the ringing screen.
///
/// Without Firebase set up (no google-services.json yet) everything here
/// quietly does nothing and the apps work as before.
abstract final class RunitPush {
  static final _local = FlutterLocalNotificationsPlugin();
  static final _taps = StreamController<PushTap>.broadcast();
  static bool _ready = false;
  static bool _localReady = false;

  /// Taps that happened before the app was listening (cold start).
  static PushTap? pendingTap;

  /// The cold-start tap, once. Each app's signed-in shell calls this after
  /// its first frame (so the splash screen can't navigate over it).
  static PushTap? takePending() {
    final tap = pendingTap;
    pendingTap = null;
    return tap;
  }

  /// Taps while running. Apps navigate on these.
  static Stream<PushTap> get taps => _taps.stream;

  /// Set by the customer tracking screen so its own order doesn't pop a
  /// banner on top of the live view.
  static String? visibleOrderId;

  /// Set by the runner ringing screen so a push for the same order doesn't
  /// ring twice.
  static String? ringingOrderId;

  static bool get isAvailable => _ready;

  static const orders = AndroidNotificationChannel(
    'orders',
    'Order updates',
    description: 'Runner found, picked up, arrived, delivered',
    importance: Importance.high,
  );

  static const news = AndroidNotificationChannel(
    'news',
    'Announcements',
    description: 'News and offers from RunIt',
    importance: Importance.high,
  );

  static const ring = AndroidNotificationChannel(
    'ring_v1',
    'Incoming orders',
    description: 'Rings when an order near you needs a runner',
    importance: Importance.max,
    sound: RawResourceAndroidNotificationSound('ring'),
    audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
    enableVibration: true,
  );

  static int _idFor(String orderId) => orderId.hashCode & 0x7fffffff;

  static bool _isRunner = false;

  /// Called from [runRunit] before the app starts.
  static Future<void> init(AppKind kind) async {
    _isRunner = kind == AppKind.runner;
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('[RunIt] Push off — Firebase isn’t set up for this app yet ($e)');
      return;
    }
    FirebaseMessaging.onBackgroundMessage(runitBackgroundMessage);
    await _initLocal();

    // Opened from a notification while the app was closed.
    final launch = await _local.getNotificationAppLaunchDetails();
    final launchPayload = launch?.notificationResponse?.payload;
    if ((launch?.didNotificationLaunchApp ?? false) && launchPayload != null) {
      pendingTap = _parse(launchPayload);
    }
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null && pendingTap == null) pendingTap = _tapFromData(initial.data);

    FirebaseMessaging.onMessageOpenedApp.listen((m) {
      final tap = _tapFromData(m.data);
      if (tap != null) _taps.add(tap);
    });
    FirebaseMessaging.onMessage.listen(_onForeground);
    _ready = true;
  }

  static Future<void> _initLocal() async {
    if (_localReady) return;
    await _local.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: (r) {
        final tap = r.payload == null ? null : _parse(r.payload!);
        if (tap != null) _taps.add(tap);
      },
    );
    final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    try {
      await android?.createNotificationChannel(orders);
      await android?.createNotificationChannel(news);
      // The ringtone (res/raw/ring) only exists in the runner app.
      if (_isRunner) await android?.createNotificationChannel(ring);
    } catch (e) {
      debugPrint('[RunIt] notification channel setup failed: $e');
    }
    _localReady = true;
  }

  static PushTap? _parse(String payload) {
    final i = payload.indexOf(':');
    if (i <= 0) return null;
    return PushTap(kind: payload.substring(0, i), orderId: payload.substring(i + 1));
  }

  static PushTap? _tapFromData(Map<String, dynamic> data) {
    final id = data['order_id'] as String?;
    final kind = data['kind'] as String?;
    if (id == null || id.isEmpty || kind == null) return null;
    return PushTap(kind: kind, orderId: id);
  }

  /// App open and visible. Rings are handled in-app (realtime), so only show
  /// order updates — unless that order is already on screen.
  static Future<void> _onForeground(RemoteMessage m) async {
    final data = m.data;
    final kind = data['kind'] as String? ?? '';
    final orderId = data['order_id'] as String? ?? '';
    if (kind == 'ring') return;
    if (kind == 'ring_end') {
      await cancelRing(orderId);
      return;
    }
    if (orderId.isNotEmpty && orderId == visibleOrderId) return;
    final title = m.notification?.title ?? data['title'] as String?;
    final body = m.notification?.body ?? data['body'] as String?;
    if (title == null) return;
    await _local.show(
      id: _idFor(orderId),
      title: title,
      body: body,
      payload: '$kind:$orderId',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          orders.id,
          orders.name,
          channelDescription: orders.description,
          importance: Importance.high,
          priority: Priority.high,
          tag: orderId,
        ),
      ),
    );
  }

  /// Data messages in the background (and the background isolate).
  static Future<void> handleBackgroundData(Map<String, dynamic> data) async {
    // Only the runner app ever receives rings.
    if (data['kind'] == 'ring' || data['kind'] == 'ring_end') _isRunner = true;
    await _initLocal();
    final kind = data['kind'] as String? ?? '';
    final orderId = data['order_id'] as String? ?? '';
    if (orderId.isEmpty) return;
    if (kind == 'ring_end') {
      await cancelRing(orderId);
      return;
    }
    if (kind != 'ring') return;

    final expires = DateTime.tryParse(data['expires_at'] as String? ?? '');
    final left = expires?.difference(DateTime.now()).inMilliseconds ?? 20000;
    if (left <= 1000) return; // already over

    await _local.show(
      id: _idFor(orderId),
      title: data['title'] as String? ?? 'New order nearby',
      body: data['body'] as String? ?? 'Tap to see it',
      payload: 'ring:$orderId',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          ring.id,
          ring.name,
          channelDescription: ring.description,
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.call,
          fullScreenIntent: true,
          ongoing: true,
          autoCancel: true,
          sound: const RawResourceAndroidNotificationSound('ring'),
          audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
          timeoutAfter: left,
          visibility: NotificationVisibility.public,
          // FLAG_INSISTENT: keep ringing until answered or timed out.
          additionalFlags: Int32List.fromList(const [4]),
        ),
      ),
    );
  }

  static Future<void> cancelRing(String orderId) async {
    if (orderId.isEmpty) return;
    try {
      await _initLocal();
      await _local.cancel(id: _idFor(orderId));
    } catch (_) {}
  }

  /// Notification permission (Android 13+), and for runners the "full-screen
  /// over the lock screen" permission Android 14+ asks for separately.
  static Future<void> askPermissions({bool fullScreen = false}) async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
      if (fullScreen) {
        final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        await android?.requestFullScreenIntentPermission();
      }
    } catch (e) {
      debugPrint('[RunIt] permission request failed: $e');
    }
  }

  // ── Device tokens ────────────────────────────────────────────────────────
  // Lives as long as the app does.
  // ignore: cancel_subscriptions
  static StreamSubscription<String>? _refresh;
  static String? _token;

  static Future<void> register(SupabaseClient db, AppKind kind) async {
    if (!_ready) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) return;
      _token = token;
      await _save(db, kind, token);
      _refresh ??= FirebaseMessaging.instance.onTokenRefresh.listen((t) {
        _token = t;
        _save(db, kind, t).ignore();
      });
    } catch (e) {
      debugPrint('[RunIt] push token not registered: $e');
    }
  }

  static Future<void> _save(SupabaseClient db, AppKind kind, String token) => db.rpc<dynamic>(
        'register_push_token',
        params: {'p_token': token, 'p_app': kind == AppKind.runner ? 'runner' : 'user', 'p_platform': 'android'},
      );

  // ── Broadcast topics (announcements) ─────────────────────────────────────
  static const _topicKey = 'runit.push_topic_campus';

  /// Subscribes this phone to `<app>_all` and `<app>_<CAMPUS>`, moving the
  /// campus topic when the home campus changes.
  static Future<void> syncTopics(AppKind kind, String? campusCode, SharedPreferences prefs) async {
    if (!_ready) return;
    final app = kind == AppKind.runner ? 'runner' : 'user';
    try {
      final m = FirebaseMessaging.instance;
      await m.subscribeToTopic('${app}_all');
      final previous = prefs.getString(_topicKey);
      if (previous != null && previous != campusCode) await m.unsubscribeFromTopic('${app}_$previous');
      if (campusCode != null) {
        await m.subscribeToTopic('${app}_$campusCode');
        await prefs.setString(_topicKey, campusCode);
      } else {
        await prefs.remove(_topicKey);
      }
    } catch (e) {
      debugPrint('[RunIt] topic sync failed: $e');
    }
  }

  /// Before signing out: stop sending this account's pushes to this phone.
  static Future<void> unregister([SupabaseClient? client]) async {
    if (!_ready) return;
    final db = client ?? Supabase.instance.client;
    final token = _token;
    if (!_ready || token == null) return;
    try {
      await db.rpc<dynamic>('unregister_push_token', params: {'p_token': token});
    } catch (_) {}
  }
}

/// Runs in a background isolate when a data message arrives and the app
/// isn't in the foreground.
@pragma('vm:entry-point')
Future<void> runitBackgroundMessage(RemoteMessage message) async {
  await Firebase.initializeApp();
  await RunitPush.handleBackgroundData(message.data);
}

/// Put once above each app (in MaterialApp.builder): registers this phone
/// for push when someone signs in, asks for notification permission, and
/// forwards taps to [onTap].
class RunitPushScope extends ConsumerStatefulWidget {
  const RunitPushScope({super.key, required this.onTap, required this.child});

  final void Function(PushTap tap) onTap;
  final Widget child;

  @override
  ConsumerState<RunitPushScope> createState() => _RunitPushScopeState();
}

class _RunitPushScopeState extends ConsumerState<RunitPushScope> {
  StreamSubscription<PushTap>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = RunitPush.taps.listen(widget.onTap);
    ref.listenManual(currentUserIdProvider, (_, uid) {
      if (uid == null || !ref.read(supabaseReadyProvider)) return;
      final kind = ref.read(appKindProvider);
      RunitPush.register(Supabase.instance.client, kind).then((_) {
        // Customers are asked right away; runners when they first go online.
        if (kind == AppKind.user) RunitPush.askPermissions();
      });
    }, fireImmediately: true);

    // Announcements reach everyone on the campus through FCM topics.
    ref.listenManual(myCampusProvider, (_, next) {
      final campus = next.value;
      if (campus == null || !RunitPush.isAvailable) return;
      RunitPush.syncTopics(ref.read(appKindProvider), campus.code, ref.read(sharedPreferencesProvider));
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
