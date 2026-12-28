import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

double? _d(Object? v) => switch (v) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s),
      _ => null,
    };

/// Where a suggestion came from; decides its icon and how it's ranked.
enum PlaceSource { saved, recent, campus, map }

/// One row in the map picker's search list (or the result of a pick).
@immutable
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.name,
    required this.lat,
    required this.lng,
    required this.source,
    this.subtitle,
    this.kind,
    this.distanceM,
    this.savedId,
  });

  final String name;
  final String? subtitle;
  final double lat;
  final double lng;
  final PlaceSource source;

  /// campus_places.kind or a saved place's icon name.
  final String? kind;
  final int? distanceM;

  /// Set for saved places (so they can be deleted).
  final String? savedId;

  IconData get icon {
    switch (source) {
      case PlaceSource.saved:
        return SavedPlace.iconFor(kind);
      case PlaceSource.recent:
        return Icons.history_rounded;
      case PlaceSource.map:
        return Icons.place_outlined;
      case PlaceSource.campus:
        return switch (kind) {
          'hall' || 'hostel' => Icons.apartment_rounded,
          'faculty' => Icons.school_outlined,
          'food' => Icons.restaurant_rounded,
          'shop' => Icons.storefront_outlined,
          'print' => Icons.print_outlined,
          'pharmacy' => Icons.local_pharmacy_outlined,
          'gas' => Icons.local_fire_department_outlined,
          'gate' => Icons.fence_rounded,
          'landmark' => Icons.flag_outlined,
          _ => Icons.location_city_rounded,
        };
    }
  }

  Map<String, Object?> toJson() => {
        'name': name,
        'subtitle': subtitle,
        'lat': lat,
        'lng': lng,
        'kind': kind,
      };

  static PlaceSuggestion? recentFromJson(Object? raw) {
    if (raw is! Map) return null;
    final lat = _d(raw['lat']), lng = _d(raw['lng']);
    final name = raw['name'];
    if (lat == null || lng == null || name is! String) return null;
    return PlaceSuggestion(
      name: name,
      subtitle: raw['subtitle'] as String?,
      lat: lat,
      lng: lng,
      kind: raw['kind'] as String?,
      source: PlaceSource.recent,
    );
  }
}

/// What the map picker hands back: the point, plus a name when we know one.
@immutable
class PickedLocation {
  const PickedLocation({required this.lat, required this.lng, this.label, this.nearby, this.note});

  final double lat;
  final double lng;

  /// The exact name, when the spot came from search or a saved place
  /// ("Valco Hall"). Safe to prefill a form with.
  final String? label;

  /// A looser description of a dragged pin ("Near Valco Hall").
  final String? nearby;

  /// A saved place's note ("Room 214").
  final String? note;

  /// Best thing to show for this spot.
  String get display => label ?? nearby ?? 'Pinned on the map';
}

@immutable
class SavedPlace {
  const SavedPlace({
    required this.id,
    required this.label,
    required this.lat,
    required this.lng,
    required this.icon,
    this.name,
    this.note,
  });

  factory SavedPlace.fromJson(Map<String, dynamic> j) => SavedPlace(
        id: j['id'] as String,
        label: j['label'] as String? ?? 'Place',
        name: j['name'] as String?,
        note: j['note'] as String?,
        icon: j['icon'] as String? ?? 'star',
        lat: _d(j['lat']) ?? 0,
        lng: _d(j['lng']) ?? 0,
      );

  final String id;
  final String label;
  final String? name;
  final String? note;
  final String icon;
  final double lat;
  final double lng;

  static const icons = ['home', 'hall', 'work', 'food', 'heart', 'star'];

  static IconData iconFor(String? name) => switch (name) {
        'home' => Icons.home_rounded,
        'hall' => Icons.apartment_rounded,
        'work' => Icons.work_outline_rounded,
        'food' => Icons.restaurant_rounded,
        'heart' => Icons.favorite_rounded,
        _ => Icons.star_rounded,
      };

  PlaceSuggestion toSuggestion() => PlaceSuggestion(
        name: label,
        subtitle: [name, note].where((s) => s != null && s.isNotEmpty).join(' · '),
        lat: lat,
        lng: lng,
        kind: icon,
        source: PlaceSource.saved,
        savedId: id,
      );
}

/// Finding places: the campus list in Supabase first, then OpenStreetMap
/// (Photon) for everything else, plus saved and recent spots.
class PlacesRepository {
  PlacesRepository(this._db, this._prefs, {http.Client? client}) : _http = client ?? http.Client();

  final SupabaseClient _db;
  final SharedPreferences _prefs;
  final http.Client _http;

  static const _recentKey = 'runit.recent_places';
  static const _photon = 'photon.komoot.io';
  static const _headers = {'User-Agent': 'RunIt/0.5 (+https://runitgh.com)'};

  // ── Campus places ────────────────────────────────────────────────────────
  Future<List<PlaceSuggestion>> searchCampus(
    String campusId,
    String query, {
    double? nearLat,
    double? nearLng,
  }) async {
    final data = await _db.rpc<dynamic>('search_places', params: {
      'p_campus_id': campusId,
      'p_query': query,
      'p_lat': nearLat,
      'p_lng': nearLng,
      'p_limit': 8,
    });
    return [
      for (final row in (data as List).cast<Map<String, dynamic>>())
        PlaceSuggestion(
          name: row['name'] as String,
          lat: _d(row['lat']) ?? 0,
          lng: _d(row['lng']) ?? 0,
          kind: row['kind'] as String?,
          distanceM: (row['distance_m'] as num?)?.toInt(),
          subtitle: 'On campus',
          source: PlaceSource.campus,
        ),
    ];
  }

  /// "Near Valco Hall" label for a point, from campus places, then OSM.
  Future<String?> labelFor(double lat, double lng) async {
    try {
      final data = await _db.rpc<dynamic>('nearest_place', params: {'p_lat': lat, 'p_lng': lng});
      if (data is List && data.isNotEmpty) {
        final row = data.first as Map;
        final d = (row['distance_m'] as num?)?.toInt() ?? 0;
        return d < 25 ? row['name'] as String : 'Near ${row['name']}';
      }
    } catch (_) {
      // fall through to OSM
    }
    try {
      final res = await _http
          .get(
            Uri.https(_photon, '/reverse', {'lat': '$lat', 'lon': '$lng', 'limit': '1', 'radius': '0.3'}),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final features = (jsonDecode(res.body) as Map)['features'] as List? ?? const [];
      if (features.isEmpty) return null;
      final p = (features.first as Map)['properties'] as Map? ?? const {};
      final name = p['name'] as String? ?? p['street'] as String?;
      return name == null ? null : 'Near $name';
    } catch (_) {
      return null;
    }
  }

  // ── OpenStreetMap (Photon) ───────────────────────────────────────────────
  /// Places around [nearLat]/[nearLng], kept within ~4 km of it.
  Future<List<PlaceSuggestion>> searchMap(
    String query, {
    required double nearLat,
    required double nearLng,
  }) async {
    const box = 0.04;
    final uri = Uri.https(_photon, '/api', {
      'q': query,
      'lat': '$nearLat',
      'lon': '$nearLng',
      'limit': '8',
      'lang': 'en',
      'bbox': '${nearLng - box},${nearLat - box},${nearLng + box},${nearLat + box}',
    });
    final res = await _http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw StateError('Map search is unavailable right now');
    final features = (jsonDecode(res.body) as Map)['features'] as List? ?? const [];
    final out = <PlaceSuggestion>[];
    for (final f in features.cast<Map<String, dynamic>>()) {
      final coords = (f['geometry'] as Map?)?['coordinates'] as List?;
      final p = f['properties'] as Map? ?? const {};
      final name = (p['name'] ?? p['street']) as String?;
      if (coords == null || coords.length < 2 || name == null) continue;
      final street = p['street'] as String?;
      out.add(PlaceSuggestion(
        name: name,
        subtitle: [
          if (street != null && street != name) street,
          p['district'] ?? p['locality'],
          p['city'],
        ].whereType<String>().where((s) => s.isNotEmpty).join(', '),
        lat: _d(coords[1]) ?? 0,
        lng: _d(coords[0]) ?? 0,
        kind: p['osm_value'] as String?,
        source: PlaceSource.map,
      ));
    }
    return out;
  }

  // ── Saved places ─────────────────────────────────────────────────────────
  Future<List<SavedPlace>> savedPlaces() async {
    final rows = await _db.from('saved_places').select().order('created_at');
    return rows.map(SavedPlace.fromJson).toList();
  }

  Future<SavedPlace> savePlace({
    required String label,
    required double lat,
    required double lng,
    String icon = 'star',
    String? name,
    String? note,
  }) async {
    final row = await _db
        .from('saved_places')
        .insert({
          'label': label.trim(),
          'name': name?.trim(),
          'note': note?.trim(),
          'icon': icon,
          'lat': lat,
          'lng': lng,
        })
        .select()
        .single();
    return SavedPlace.fromJson(row);
  }

  Future<void> deleteSavedPlace(String id) async {
    await _db.from('saved_places').delete().eq('id', id);
  }

  // ── Recent picks (this phone only) ───────────────────────────────────────
  List<PlaceSuggestion> recent() {
    try {
      final raw = jsonDecode(_prefs.getString(_recentKey) ?? '[]') as List;
      return raw.map(PlaceSuggestion.recentFromJson).whereType<PlaceSuggestion>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> remember(PlaceSuggestion place) async {
    final list = recent()
        .where((p) => p.name != place.name || (p.lat - place.lat).abs() > 0.0002)
        .toList()
      ..insert(0, place);
    await _prefs.setString(_recentKey, jsonEncode(list.take(6).map((p) => p.toJson()).toList()));
  }
}
