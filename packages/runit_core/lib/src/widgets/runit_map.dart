import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../config/app_kind.dart';
import '../motion/motion.dart';
import '../services/device.dart';
import '../theme/runit_colors.dart';

/// OpenStreetMap tiles, darkened in dark mode.
///
/// The public OSM tile server is fine for development and a small launch.
/// Before scaling up, switch [urlTemplate] to a paid provider (see README).
class RunitTiles extends ConsumerWidget {
  const RunitTiles({super.key});

  static const urlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final kind = ref.watch(appKindProvider);
    return TileLayer(
      urlTemplate: urlTemplate,
      userAgentPackageName:
          kind == AppKind.runner ? 'com.runitgh.runit_runner' : 'com.runitgh.runit_user',
      tileBuilder: dark ? darkModeTileBuilder : null,
    );
  }
}

/// The required "© OpenStreetMap contributors" credit.
class RunitMapAttribution extends StatelessWidget {
  const RunitMapAttribution({super.key});

  @override
  Widget build(BuildContext context) => const RichAttributionWidget(
        alignment: AttributionAlignment.bottomLeft,
        attributions: [TextSourceAttribution('OpenStreetMap contributors')],
      );
}

/// Blue "you are here" dot with a soft pulse.
class PulsingLocationDot extends StatefulWidget {
  const PulsingLocationDot({super.key, this.size = 18, this.color = const Color(0xFF2F7BFF)});

  final double size;
  final Color color;

  @override
  State<PulsingLocationDot> createState() => _PulsingLocationDotState();
}

class _PulsingLocationDotState extends State<PulsingLocationDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context).decorative) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return RepaintBoundary(child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOut.transform(_c.value);
        return Stack(
          alignment: Alignment.center,
          children: [
            if (_c.isAnimating)
              Container(
                width: s + s * 2.2 * t,
                height: s + s * 2.2 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.28 * (1 - t)),
                ),
              ),
            Container(
              width: s,
              height: s,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 6)],
              ),
            ),
          ],
        );
      },
    ));
  }
}

/// Follows the phone's GPS and draws the blue dot. Silent if location is off.
/// [onFix] fires with every new position (handy for "centre on me").
class MyLocationLayer extends StatefulWidget {
  const MyLocationLayer({super.key, this.onFix});

  final ValueChanged<LatLng>? onFix;

  @override
  State<MyLocationLayer> createState() => _MyLocationLayerState();
}

class _MyLocationLayerState extends State<MyLocationLayer> {
  StreamSubscription<LatLngRecord>? _sub;
  LatLng? _here;

  @override
  void initState() {
    super.initState();
    DeviceLocation.lastKnown().then((p) {
      if (p != null && mounted && _here == null) setState(() => _here = LatLng(p.lat, p.lng));
    });
    _sub = DeviceLocation.watch(distanceFilter: 5).listen(
      (p) {
        if (!mounted) return;
        final here = LatLng(p.lat, p.lng);
        setState(() => _here = here);
        widget.onFix?.call(here);
      },
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final here = _here;
    if (here == null) return const SizedBox.shrink();
    return MarkerLayer(
      markers: [
        Marker(point: here, width: 64, height: 64, child: const PulsingLocationDot()),
      ],
    );
  }
}

/// A lettered stop pin ("A" pickup, "B" drop-off) whose tip sits on the point.
/// Use with `Marker(alignment: Alignment.topCenter, …)`.
class StopPin extends StatelessWidget {
  const StopPin({super.key, required this.letter, required this.color, this.label});

  final String letter;
  final Color color;
  final String? label;

  static const width = 140.0;
  static const height = 76.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SizedBox(
      width: width,
      height: height,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (label != null)
            Container(
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 6)],
              ),
              child: Text(
                label!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          Stack(
            alignment: const Alignment(0, -0.35),
            children: [
              Icon(Icons.location_on_rounded, size: 40, color: color),
              Text(letter,
                  style: text.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Runner on the map: a mint disc with a heading arrow and a breathing halo.
class RunnerMarker extends StatefulWidget {
  const RunnerMarker({super.key, this.heading, this.icon = Icons.directions_walk_rounded, this.live = true});

  final double? heading;
  final IconData icon;
  final bool live;

  @override
  State<RunnerMarker> createState() => _RunnerMarkerState();
}

class _RunnerMarkerState extends State<RunnerMarker> with SingleTickerProviderStateMixin {
  late final AnimationController _halo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context).decorative && widget.live) {
      if (!_halo.isAnimating) _halo.repeat();
    } else {
      _halo.stop();
    }
  }

  @override
  void dispose() {
    _halo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.live ? RunitColors.mint : RunitColors.muted;
    final heading = widget.heading;
    return RepaintBoundary(child: AnimatedBuilder(
      animation: _halo,
      builder: (context, child) {
        final t = Curves.easeOut.transform(_halo.value);
        return Stack(
          alignment: Alignment.center,
          children: [
            if (_halo.isAnimating)
              Container(
                width: 40 + 36 * t,
                height: 40 + 36 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.3 * (1 - t)),
                ),
              ),
            if (heading != null)
              Transform.rotate(
                angle: heading * math.pi / 180,
                child: const SizedBox(
                  width: 62,
                  height: 62,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Icon(Icons.navigation_rounded, size: 18, color: RunitColors.cyprus),
                  ),
                ),
              ),
            child!,
          ],
        );
      },
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 8)],
        ),
        child: Icon(widget.icon, color: RunitColors.cyprusInk, size: 22),
      ),
    ));
  }
}

/// Moves a [MapController] smoothly instead of jumping.
class MapFlight {
  MapFlight(this.vsync, this.controller);

  final TickerProvider vsync;
  final MapController controller;
  AnimationController? _anim;

  void flyTo(LatLng target, double zoom, {Duration duration = const Duration(milliseconds: 700)}) {
    _anim?.dispose();
    final camera = controller.camera;
    if (duration == Duration.zero) {
      controller.move(target, zoom);
      return;
    }
    final lat = Tween<double>(begin: camera.center.latitude, end: target.latitude);
    final lng = Tween<double>(begin: camera.center.longitude, end: target.longitude);
    final z = Tween<double>(begin: camera.zoom, end: zoom);
    final anim = AnimationController(vsync: vsync, duration: duration);
    final curved = CurvedAnimation(parent: anim, curve: Curves.easeInOutCubic);
    anim.addListener(() {
      // A gentle zoom-out in the middle of long hops reads as "flying".
      final dip = math.sin(curved.value * math.pi) * 0.6;
      controller.move(
        LatLng(lat.transform(curved.value), lng.transform(curved.value)),
        z.transform(curved.value) - dip,
      );
    });
    _anim = anim..forward();
  }

  void dispose() {
    _anim?.dispose();
    _anim = null;
  }
}
