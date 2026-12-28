import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:runit_core/runit_core.dart';

/// Invisible worker that runs while a runner is online:
/// * reports location so dispatch can ring the nearest runners — every 40 m
///   normally, every 8 m during a delivery so the customer's map stays live;
/// * watches offers and calls [onRing] the moment a new one starts ringing
///   (only when [ring] is true, i.e. not on a delivery).
///
/// (Ringing while the app is closed comes with push notifications in M6.)
class DispatchListener extends ConsumerStatefulWidget {
  const DispatchListener({
    super.key,
    required this.online,
    required this.onRing,
    required this.child,
    this.ring = true,
    this.tracking = false,
  });

  final bool online;
  final bool ring;
  final bool tracking;
  final ValueChanged<OrderOffer> onRing;
  final Widget child;

  @override
  ConsumerState<DispatchListener> createState() => _DispatchListenerState();
}

class _DispatchListenerState extends ConsumerState<DispatchListener> {
  StreamSubscription<LocationFix>? _gps;
  Timer? _heartbeat;
  LocationFix? _last;
  final _rung = <int>{};
  String? _locationProblem;

  @override
  void initState() {
    super.initState();
    if (widget.online) _start();
    // fireImmediately: an offer may already be ringing when this screen opens.
    ref.listenManual(myOffersProvider, (_, next) => _check(next.value), fireImmediately: true);
  }

  void _check(List<OrderOffer>? offers) {
    if (!widget.online || !widget.ring) return;
    for (final offer in offers ?? const <OrderOffer>[]) {
      if (offer.isLiveRing && _rung.add(offer.id)) {
        // Navigate after this frame; listeners can fire mid-build.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onRing(offer);
        });
        break; // one ring at a time
      }
    }
  }

  @override
  void didUpdateWidget(DispatchListener old) {
    super.didUpdateWidget(old);
    if (widget.online && !old.online) {
      _start();
    } else if (!widget.online && old.online) {
      _stop();
    } else if (widget.online && widget.tracking != old.tracking) {
      _stop();
      _start(); // new reporting rate
    }
    if (widget.ring && (!old.ring || !old.online)) _check(ref.read(myOffersProvider).value);
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _start() {
    final repo = ref.read(ordersRepositoryProvider);
    final tracking = widget.tracking;
    _gps = DeviceLocation.watchFixes(distanceFilter: tracking ? 8 : 40).listen(
      (p) {
        _last = p;
        repo.updateLocation(p.lat, p.lng, heading: p.heading, speed: p.speed).ignore();
        if (_locationProblem != null && mounted) setState(() => _locationProblem = null);
      },
      onError: (Object e) {
        if (mounted) setState(() => _locationProblem = friendlyError(e));
      },
    );
    // Re-send even when standing still, so dispatch (and the customer) know
    // the position is fresh.
    _heartbeat = Timer.periodic(Duration(seconds: tracking ? 20 : 60), (_) {
      final p = _last;
      if (p != null) repo.updateLocation(p.lat, p.lng, heading: p.heading, speed: p.speed).ignore();
    });
  }

  void _stop() {
    _gps?.cancel();
    _gps = null;
    _heartbeat?.cancel();
    _heartbeat = null;
  }

  @override
  Widget build(BuildContext context) {
    final problem = _locationProblem;
    return Column(
      children: [
        AnimatedSize(
          duration: Motion.of(context).essential(MotionTokens.standard),
          child: problem == null || !widget.online
              ? const SizedBox(width: double.infinity)
              : Material(
                  color: RunitColors.amber.withValues(alpha: 0.18),
                  child: InkWell(
                    onTap: DeviceLocation.openSettings,
                    child: Padding(
                      padding: const EdgeInsets.all(Space.md),
                      child: Row(
                        children: [
                          const Icon(Icons.location_off_rounded, color: RunitColors.amber),
                          const SizedBox(width: Space.sm),
                          Expanded(child: Text('$problem You’ll only get orders from the feed.')),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}
