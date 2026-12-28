import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

typedef LatLngRecord = ({double lat, double lng});

/// A GPS reading with direction (degrees from north) and speed (m/s) when
/// the phone knows them.
typedef LocationFix = ({double lat, double lng, double? heading, double? speed});

/// GPS access with friendly errors.
abstract final class DeviceLocation {
  /// Current position. Asks for permission if needed. Throws [StateError]
  /// with a readable message when location is off or refused.
  static Future<LatLngRecord> current() async {
    await _ensurePermission();
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 15));
    return (lat: pos.latitude, lng: pos.longitude);
  }

  /// Last known position without waiting for a fresh fix (may be null).
  static Future<LatLngRecord?> lastKnown() async {
    try {
      final pos = await Geolocator.getLastKnownPosition();
      return pos == null ? null : (lat: pos.latitude, lng: pos.longitude);
    } catch (_) {
      return null;
    }
  }

  /// Position updates after moving [distanceFilter] metres.
  static Stream<LatLngRecord> watch({int distanceFilter = 30}) async* {
    await _ensurePermission();
    yield* Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilter,
      ),
    ).map((p) => (lat: p.latitude, lng: p.longitude));
  }

  /// Like [watch], with heading and speed (used for live tracking).
  static Stream<LocationFix> watchFixes({int distanceFilter = 10}) async* {
    await _ensurePermission();
    yield* Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilter,
      ),
    ).map((p) => (
          lat: p.latitude,
          lng: p.longitude,
          heading: p.heading >= 0 && p.speed > 0.5 ? p.heading : null,
          speed: p.speed >= 0 ? p.speed : null,
        ));
  }

  static Future<void> _ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('Turn on Location on your phone, then try again.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw StateError('Location is blocked for RunIt. Allow it in Settings → Apps → RunIt → Permissions.');
    }
    if (permission == LocationPermission.denied) {
      throw StateError('RunIt needs your location for this.');
    }
  }

  static Future<bool> openSettings() => Geolocator.openAppSettings();
}

/// Phone calls, SMS and navigation hand-offs.
abstract final class Launch {
  static Future<bool> call(String phone) =>
      launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'\s'), '')));

  static Future<bool> sms(String phone) =>
      launchUrl(Uri(scheme: 'sms', path: phone.replaceAll(RegExp(r'\s'), '')));

  /// Opens Google Maps (or the browser) with walking/riding directions.
  static Future<bool> directions(double lat, double lng) => launchUrl(
        Uri.https('www.google.com', '/maps/dir/', {
          'api': '1',
          'destination': '$lat,$lng',
          'travelmode': 'walking',
        }),
        mode: LaunchMode.externalApplication,
      );
}
