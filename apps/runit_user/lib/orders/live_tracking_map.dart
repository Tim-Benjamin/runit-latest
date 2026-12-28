import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:runit_core/runit_core.dart';

/// Map card on the tracking screen: pickup (A), drop-off (B) and the runner,
/// who glides between position reports instead of jumping.
class LiveTrackingMap extends ConsumerStatefulWidget {
  const LiveTrackingMap({super.key, required this.order, this.method, this.fullScreen = false});

  final RunitOrder order;
  final DeliveryMethod? method;

  /// Fills the screen (opened from the expand button).
  final bool fullScreen;

  /// Opens the map full screen. It follows the order live and closes itself
  /// when the delivery ends (the runner's position stops being shared then).
  static Future<void> openFullScreen(BuildContext context, String orderId, DeliveryMethod? method) {
    final duration = Motion.of(context).essential(const Duration(milliseconds: 480));
    return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (_, __, ___) => _FullScreenTracking(orderId: orderId, method: method),
      transitionsBuilder: (context, a, b, child) => runitTransition(RunitTransition.slideUp, context, a, b, child),
    ));
  }

  @override
  ConsumerState<LiveTrackingMap> createState() => _LiveTrackingMapState();
}

class _LiveTrackingMapState extends ConsumerState<LiveTrackingMap> with TickerProviderStateMixin {
  final _map = MapController();
  bool _ready = false;
  bool _userMoved = false;
  Timer? _clock;

  // Runner glide.
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..addListener(() => setState(() {}));
  LatLng? _from;
  LatLng? _to;

  LatLng? get _runner {
    final from = _from, to = _to;
    if (to == null) return null;
    if (from == null) return to;
    final t = Curves.easeInOut.transform(_glide.value);
    return LatLng(
      from.latitude + (to.latitude - from.latitude) * t,
      from.longitude + (to.longitude - from.longitude) * t,
    );
  }

  LatLng get _drop => LatLng(widget.order.dropoffLat, widget.order.dropoffLng);
  LatLng? get _pickup => widget.order.hasPickupPoint ? LatLng(widget.order.pickupLat!, widget.order.pickupLng!) : null;

  /// Where the runner is heading now: the pickup until they've collected.
  LatLng get _target =>
      widget.order.status == OrderStatus.accepted && _pickup != null ? _pickup! : _drop;

  @override
  void initState() {
    super.initState();
    // Re-render "updated 12 s ago".
    _clock = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _glide.dispose();
    _map.dispose();
    super.dispose();
  }

  void _onLocation(RunnerLocation? loc) {
    if (loc == null) return;
    final next = LatLng(loc.lat, loc.lng);
    final current = _runner;
    setState(() {
      _from = current;
      _to = next;
    });
    if (current == null || Motion.of(context).isOff) {
      _glide.value = 1;
    } else {
      _glide.forward(from: 0);
    }
    _fit();
  }

  void _fit({bool force = false}) {
    if (!_ready || (_userMoved && !force)) return;
    final points = <LatLng>[_drop, ?_pickup, ?_to];
    if (points.length < 2) {
      _map.move(points.first, 17);
      return;
    }
    _map.fitCamera(CameraFit.coordinates(
      coordinates: points,
      padding: const EdgeInsets.fromLTRB(48, 72, 48, 48),
      maxZoom: 18,
    ));
  }

  double get _metresPerSecond => switch (widget.method) {
        DeliveryMethod.bicycle => 4,
        DeliveryMethod.motorbike => 8,
        DeliveryMethod.car => 7,
        _ => 1.3,
      };

  @override
  Widget build(BuildContext context) {
    final runnerId = widget.order.runnerId;
    if (runnerId != null) {
      ref.listen(runnerLocationProvider(runnerId), (_, next) => _onLocation(next.value));
    }
    final loc = runnerId == null ? null : ref.watch(runnerLocationProvider(runnerId)).value;
    if (_to == null && loc != null) {
      // First value arrived before the listener: place without animating.
      _to = LatLng(loc.lat, loc.lng);
      WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
    }

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final runner = _runner;
    final pickup = _pickup;
    final live = loc?.isFresh ?? false;

    String status;
    if (loc == null) {
      status = 'Waiting for your runner’s location…';
    } else {
      final metres = const Distance().as(LengthUnit.Meter, LatLng(loc.lat, loc.lng), _target);
      final speed = (loc.speed ?? 0) > 0.5 ? loc.speed! : _metresPerSecond;
      final minutes = (metres / speed / 60).ceil();
      final where = widget.order.status == OrderStatus.accepted && pickup != null ? 'from pickup' : 'away';
      final ago = DateTime.now().difference(loc.updatedAt).inSeconds;
      status = !live
          ? 'Last seen ${(ago / 60).floor()} min ago'
          : metres < 60
              ? (widget.order.status == OrderStatus.accepted ? 'At the pickup' : 'Almost there')
              : '~$minutes min $where · ${distanceLabel(metres.round())}';
    }

    return ClipRRect(
      borderRadius: widget.fullScreen ? BorderRadius.zero : Corners.card,
      child: SizedBox(
        height: widget.fullScreen ? double.infinity : 280,
        child: Stack(
          children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _drop,
                initialZoom: 16,
                minZoom: 12,
                maxZoom: 19,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom | InteractiveFlag.pinchMove,
                ),
                onMapReady: () {
                  _ready = true;
                  _fit();
                },
                onPositionChanged: (_, hasGesture) {
                  if (hasGesture) _userMoved = true;
                },
              ),
              children: [
                const RunitTiles(),
                if (runner != null)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [runner, _target],
                        color: RunitColors.cyprus.withValues(alpha: 0.55),
                        strokeWidth: 4,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (pickup != null)
                      Marker(
                        point: pickup,
                        width: StopPin.width,
                        height: StopPin.height,
                        alignment: Alignment.topCenter,
                        child: StopPin(letter: 'A', color: RunitColors.amber, label: widget.order.pickupName),
                      ),
                    Marker(
                      point: _drop,
                      width: StopPin.width,
                      height: StopPin.height,
                      alignment: Alignment.topCenter,
                      child: const StopPin(letter: 'B', color: RunitColors.cyprus, label: 'You'),
                    ),
                    if (runner != null)
                      Marker(
                        point: runner,
                        width: 80,
                        height: 80,
                        child: RunnerMarker(
                          heading: loc?.heading,
                          icon: widget.method?.icon ?? Icons.directions_walk_rounded,
                          live: live,
                        ),
                      ),
                  ],
                ),
                const RunitMapAttribution(),
              ],
            ),

            // Status chip.
            Positioned(
              left: widget.fullScreen ? 64 : Space.md,
              top: Space.md + (widget.fullScreen ? MediaQuery.paddingOf(context).top : 0),
              right: 64,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: Corners.pill,
                    boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 10)],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (live) const LiveDot(size: 7) else const SizedBox(width: 6),
                      const SizedBox(width: 4),
                      Flexible(
                        child: AnimatedSwitcher(
                          duration: Motion.of(context).essential(MotionTokens.standard),
                          child: Text(
                            status,
                            key: ValueKey(status),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Recentre + expand / close.
            Positioned(
              right: Space.md,
              top: Space.md + (widget.fullScreen ? MediaQuery.paddingOf(context).top : 0),
              child: Column(
                children: [
                  BouncyIconButton(
                    icon: Icons.center_focus_strong_rounded,
                    tooltip: 'Show everyone',
                    background: scheme.surface,
                    size: 42,
                    onPressed: () {
                      _userMoved = false;
                      _fit(force: true);
                    },
                  ),
                  if (!widget.fullScreen) ...[
                    const SizedBox(height: Space.sm),
                    BouncyIconButton(
                      icon: Icons.open_in_full_rounded,
                      tooltip: 'Full screen',
                      background: scheme.surface,
                      size: 42,
                      onPressed: () => LiveTrackingMap.openFullScreen(context, widget.order.id, widget.method),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.fullScreen)
              Positioned(
                left: Space.md,
                top: Space.md + MediaQuery.paddingOf(context).top,
                child: BouncyIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  background: scheme.surface,
                  size: 42,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FullScreenTracking extends ConsumerWidget {
  const _FullScreenTracking({required this.orderId, this.method});

  final String orderId;
  final DeliveryMethod? method;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(orderProvider(orderId)).value;
    // Delivery finished or cancelled: the runner's location is no longer
    // shared, so close the full-screen map.
    ref.listen(orderProvider(orderId), (_, next) {
      final o = next.value;
      if (o != null && !(o.status == OrderStatus.accepted || o.status == OrderStatus.onTheWay || o.status == OrderStatus.arrived)) {
        Navigator.of(context).maybePop();
      }
    });
    return Scaffold(
      body: order == null
          ? const Center(child: CircularProgressIndicator())
          : LiveTrackingMap(order: order, method: method, fullScreen: true),
    );
  }
}
