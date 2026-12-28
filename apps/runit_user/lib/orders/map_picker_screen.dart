import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:runit_core/runit_core.dart';

/// What the picker should show; passed as go_router `extra`.
class MapPickRequest {
  const MapPickRequest({
    required this.title,
    required this.lat,
    required this.lng,
    this.confirmLabel = 'Use this spot',
    this.pinLetter,
  });

  final String title;
  final double lat;
  final double lng;
  final String confirmLabel;

  /// "A" for pickup, "B" for drop-off. Null → plain pin.
  final String? pinLetter;
}

/// Full-screen map with a fixed centre pin.
///
/// * drag the map under the pin — it lifts while you move and drops with a
///   bounce; the spot's name appears once it settles;
/// * search campus places, then OpenStreetMap; saved and recent spots show
///   before you type;
/// * blue dot + "my location" button; save the spot for next time.
///
/// Pops with a [PickedLocation].
class MapPickerScreen extends ConsumerStatefulWidget {
  const MapPickerScreen({super.key, required this.request});

  final MapPickRequest request;

  @override
  ConsumerState<MapPickerScreen> createState() => _MapPickerScreenState();
}

class _MapPickerScreenState extends ConsumerState<MapPickerScreen> with TickerProviderStateMixin {
  final _map = MapController();
  late final _flight = MapFlight(this, _map);
  late LatLng _center = LatLng(widget.request.lat, widget.request.lng);
  bool _moving = false;
  Timer? _settle;

  // What we call the spot under the pin.
  String? _exactName; // from search / saved — kept until the map is dragged
  String? _note;
  String? _nearby; // from reverse lookup
  bool _naming = false;
  int _nameRequest = 0;

  // Search.
  final _query = TextEditingController();
  final _focus = FocusNode();
  bool _searchOpen = false;
  Timer? _searchDebounce;
  int _searchRequest = 0;
  List<PlaceSuggestion> _campusResults = const [];
  List<PlaceSuggestion> _mapResults = const [];
  bool _searchingCampus = false;
  bool _searchingMap = false;
  String? _searchProblem;

  LatLng? _myFix;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus && !_searchOpen) setState(() => _searchOpen = true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _nameSpot());
  }

  @override
  void dispose() {
    _settle?.cancel();
    _searchDebounce?.cancel();
    _flight.dispose();
    _map.dispose();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ── Map movement ─────────────────────────────────────────────────────────
  void _onMove(MapCamera camera, bool hasGesture) {
    _center = camera.center;
    if (!hasGesture) return;
    if (_exactName != null) {
      _exactName = null;
      _note = null;
    }
    if (!_moving) setState(() => _moving = true);
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      HapticFeedback.selectionClick();
      setState(() => _moving = false);
      _nameSpot();
    });
  }

  Future<void> _nameSpot() async {
    if (_exactName != null) return;
    final id = ++_nameRequest;
    final at = _center;
    setState(() => _naming = true);
    final label = await ref.read(placesRepositoryProvider).labelFor(at.latitude, at.longitude);
    if (!mounted || id != _nameRequest) return;
    setState(() {
      _nearby = label;
      _naming = false;
    });
  }

  Duration get _flyDuration => Motion.of(context).essential(const Duration(milliseconds: 800));

  void _flyTo(LatLng target, {double zoom = 18}) {
    _center = target;
    _flight.flyTo(target, zoom, duration: _flyDuration);
  }

  Future<void> _useMyLocation() async {
    HapticFeedback.lightImpact().ignore();
    try {
      final fix = _myFix;
      final LatLng here;
      if (fix != null) {
        here = fix;
      } else {
        final p = await DeviceLocation.current();
        here = LatLng(p.lat, p.lng);
      }
      if (!mounted) return;
      setState(() {
        _exactName = null;
        _note = null;
      });
      _flyTo(here, zoom: 18);
      Future<void>.delayed(_flyDuration, _nameSpot);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  // ── Search ───────────────────────────────────────────────────────────────
  void _onQuery(String q) {
    _searchDebounce?.cancel();
    final query = q.trim();
    if (query.length < 2) {
      setState(() {
        _campusResults = const [];
        _mapResults = const [];
        _searchingCampus = _searchingMap = false;
        _searchProblem = null;
      });
      return;
    }
    setState(() {
      _searchingCampus = true;
      _searchingMap = true;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 300), () => _search(query));
  }

  Future<void> _search(String query) async {
    final id = ++_searchRequest;
    final repo = ref.read(placesRepositoryProvider);
    final campus = ref.read(myCampusProvider).value;
    final near = _myFix ?? _center;

    // Campus list and the map run side by side; each fills in as it lands.
    unawaited(() async {
      try {
        final found = campus == null
            ? const <PlaceSuggestion>[]
            : await repo.searchCampus(campus.id, query, nearLat: near.latitude, nearLng: near.longitude);
        if (mounted && id == _searchRequest) {
          setState(() {
            _campusResults = found;
            _searchingCampus = false;
          });
        }
      } catch (_) {
        if (mounted && id == _searchRequest) setState(() => _searchingCampus = false);
      }
    }());

    try {
      final found = await repo.searchMap(
        query,
        nearLat: campus?.centerLat ?? near.latitude,
        nearLng: campus?.centerLng ?? near.longitude,
      );
      if (mounted && id == _searchRequest) {
        setState(() {
          _mapResults = found;
          _searchingMap = false;
          _searchProblem = null;
        });
      }
    } catch (e) {
      if (mounted && id == _searchRequest) {
        setState(() {
          _mapResults = const [];
          _searchingMap = false;
          _searchProblem = 'Map search didn’t respond. Campus places still work.';
        });
      }
    }
  }

  void _closeSearch() {
    _focus.unfocus();
    setState(() => _searchOpen = false);
  }

  void _choose(PlaceSuggestion place) {
    HapticFeedback.selectionClick();
    _closeSearch();
    _nameRequest++; // drop any reverse lookup in flight
    setState(() {
      _exactName = place.name;
      _note = place.source == PlaceSource.saved ? place.subtitle : null;
      _nearby = place.subtitle;
      _naming = false;
    });
    _flyTo(LatLng(place.lat, place.lng));
    if (place.source != PlaceSource.saved) {
      ref.read(placesRepositoryProvider).remember(place).ignore();
    }
  }

  // ── Done ─────────────────────────────────────────────────────────────────
  void _confirm() {
    final picked = PickedLocation(
      lat: _center.latitude,
      lng: _center.longitude,
      label: _exactName,
      nearby: _nearby,
      note: _note,
    );
    final remembered = _exactName ?? _nearby;
    if (remembered != null) {
      ref
          .read(placesRepositoryProvider)
          .remember(PlaceSuggestion(
            name: remembered,
            lat: picked.lat,
            lng: picked.lng,
            source: PlaceSource.recent,
          ))
          .ignore();
    }
    Navigator.of(context).pop<PickedLocation>(picked);
  }

  Future<void> _saveSpot() async {
    final saved = await showModalBottomSheet<SavedPlace>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SavePlaceSheet(
        lat: _center.latitude,
        lng: _center.longitude,
        suggestedName: _exactName ?? _nearby?.replaceFirst('Near ', ''),
      ),
    );
    if (saved == null || !mounted) return;
    ref.invalidate(savedPlacesProvider);
    setState(() {
      _exactName = saved.label;
      _note = saved.note;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved as “${saved.label}”')));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = Motion.of(context);
    final saved = ref.watch(savedPlacesProvider).value ?? const <SavedPlace>[];
    final recent = ref.watch(placesRepositoryProvider).recent();
    final title = _exactName ?? _nearby;

    return PopScope(
      canPop: !_searchOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searchOpen) _closeSearch();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _center,
                initialZoom: 17,
                minZoom: 12,
                maxZoom: 19,
                onPositionChanged: _onMove,
                onTap: (_, __) {
                  if (_searchOpen) _closeSearch();
                },
              ),
              children: [
                const RunitTiles(),
                MyLocationLayer(onFix: (p) => _myFix = p),
                const RunitMapAttribution(),
              ],
            ),

            // Centre pin (ignores touches so the map underneath stays draggable).
            IgnorePointer(
              child: Center(
                child: _Pin(
                  lifted: _moving,
                  letter: widget.request.pinLetter,
                  label: _moving || _naming ? null : title,
                ),
              ),
            ),

            // Dim the map while searching.
            IgnorePointer(
              ignoring: !_searchOpen,
              child: AnimatedOpacity(
                opacity: _searchOpen ? 1 : 0,
                duration: motion.essential(MotionTokens.standard),
                child: GestureDetector(
                  onTap: _closeSearch,
                  child: ColoredBox(color: scheme.scrim.withValues(alpha: 0.35), child: const SizedBox.expand()),
                ),
              ),
            ),

            // Top: back + search, results below.
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Column(
                  children: [
                    Row(
                      children: [
                        BouncyIconButton(
                          icon: _searchOpen ? Icons.close_rounded : Icons.arrow_back_rounded,
                          tooltip: _searchOpen ? 'Close search' : 'Back',
                          background: scheme.surface,
                          onPressed: _searchOpen ? _closeSearch : () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: Space.sm),
                        Expanded(child: _SearchBar(controller: _query, focus: _focus, hint: widget.request.title, onChanged: _onQuery)),
                      ],
                    ),
                    const SizedBox(height: Space.sm),
                    Flexible(
                      child: AnimatedSwitcher(
                        duration: motion.essential(MotionTokens.standard),
                        switchInCurve: MotionTokens.emphasizedCurve,
                        transitionBuilder: (child, a) => FadeTransition(
                          opacity: a,
                          child: SizeTransition(sizeFactor: a, alignment: Alignment.topLeft, child: child),
                        ),
                        child: !_searchOpen
                            ? const SizedBox(width: double.infinity, key: ValueKey('closed'))
                            : _ResultsPanel(
                                key: const ValueKey('open'),
                                query: _query.text.trim(),
                                saved: saved,
                                recent: recent,
                                campus: _campusResults,
                                map: _mapResults,
                                searchingCampus: _searchingCampus,
                                searchingMap: _searchingMap,
                                problem: _searchProblem,
                                onChoose: _choose,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Bottom: my location + spot card.
            if (!_searchOpen)
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        BouncyIconButton(
                          icon: Icons.my_location_rounded,
                          tooltip: 'Use my location',
                          background: scheme.surface,
                          color: const Color(0xFF2F7BFF),
                          size: 54,
                          onPressed: _useMyLocation,
                        ),
                        const SizedBox(height: Space.md),
                        _SpotCard(
                          title: title,
                          subtitle: _exactName != null ? (_note ?? _nearby) : null,
                          loading: _moving || _naming,
                          confirmLabel: widget.request.confirmLabel,
                          onConfirm: _confirm,
                          onSave: _saveSpot,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.controller, required this.focus, required this.hint, required this.onChanged});

  final TextEditingController controller;
  final FocusNode focus;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: Space.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: Corners.pill,
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 12)],
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, color: scheme.primary),
          const SizedBox(width: Space.sm),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              textCapitalization: TextCapitalization.words,
              style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: hint,
                border: InputBorder.none,
                isCollapsed: true,
                hintStyle: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? const SizedBox.shrink()
                : GestureDetector(
                    onTap: () {
                      controller.clear();
                      onChanged('');
                    },
                    child: Icon(Icons.cancel_rounded, size: 20, color: scheme.onSurfaceVariant),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ResultsPanel extends StatelessWidget {
  const _ResultsPanel({
    super.key,
    required this.query,
    required this.saved,
    required this.recent,
    required this.campus,
    required this.map,
    required this.searchingCampus,
    required this.searchingMap,
    required this.problem,
    required this.onChoose,
  });

  final String query;
  final List<SavedPlace> saved;
  final List<PlaceSuggestion> recent;
  final List<PlaceSuggestion> campus;
  final List<PlaceSuggestion> map;
  final bool searchingCampus;
  final bool searchingMap;
  final String? problem;
  final ValueChanged<PlaceSuggestion> onChoose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final typing = query.length >= 2;
    final q = query.toLowerCase();
    final savedHits = saved
        .where((s) => !typing || s.label.toLowerCase().contains(q) || (s.name ?? '').toLowerCase().contains(q))
        .map((s) => s.toSuggestion())
        .toList();

    final rows = <Widget>[];
    void header(String label, {bool loading = false}) => rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.xs),
          child: Row(
            children: [
              Text(label.toUpperCase(),
                  style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant, letterSpacing: 1.1)),
              const SizedBox(width: Space.sm),
              if (loading) const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
        ));
    void tiles(List<PlaceSuggestion> list) {
      for (final (i, p) in list.indexed) {
        rows.add(FadeSlideIn(
          key: ValueKey('${p.source.name}-${p.name}-${p.lat}'),
          delay: MotionTokens.stagger * (i.clamp(0, 5) * 0.6),
          child: _SuggestionTile(place: p, onTap: () => onChoose(p)),
        ));
      }
    }

    if (savedHits.isNotEmpty) {
      header('Saved');
      rows.add(SizedBox(
        height: 46,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          scrollDirection: Axis.horizontal,
          itemCount: savedHits.length,
          separatorBuilder: (_, __) => const SizedBox(width: Space.sm),
          itemBuilder: (context, i) => _SavedChip(place: savedHits[i], onTap: () => onChoose(savedHits[i])),
        ),
      ));
    }

    if (!typing) {
      if (recent.isNotEmpty) {
        header('Recent');
        tiles(recent);
      }
      if (recent.isEmpty && savedHits.isEmpty) {
        rows.add(Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Text('Search a hall, hostel, joint or landmark — or close this and drag the map.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        ));
      }
    } else {
      if (campus.isNotEmpty || searchingCampus) {
        header('On campus', loading: searchingCampus);
        tiles(campus);
      }
      header('Map', loading: searchingMap);
      if (map.isNotEmpty) {
        tiles(map);
      } else if (!searchingMap) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.lg, Space.md),
          child: Text(
            problem ?? (campus.isEmpty ? 'Nothing found for “$query”. Try another name, or drag the map.' : 'No other matches nearby.'),
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ));
      }
    }

    return Material(
      color: scheme.surface,
      elevation: 6,
      shadowColor: Colors.black26,
      borderRadius: Corners.card,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.62),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: Space.md),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: rows,
        ),
      ),
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({required this.place, required this.onTap});

  final PlaceSuggestion place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final campus = place.source == PlaceSource.campus;
    final d = place.distanceM;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: campus ? scheme.primaryContainer : scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(place.icon, size: 20, color: campus ? scheme.primary : scheme.onSurfaceVariant),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  if ((place.subtitle ?? '').isNotEmpty)
                    Text(place.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            if (d != null) Text(distanceLabel(d), style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _SavedChip extends StatelessWidget {
  const _SavedChip({required this.place, required this.onTap});

  final PlaceSuggestion place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PressableScale(
      child: Material(
        color: scheme.primaryContainer,
        borderRadius: Corners.pill,
        child: InkWell(
          borderRadius: Corners.pill,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(place.icon, size: 18, color: scheme.primary),
                const SizedBox(width: 6),
                Text(place.name, style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SpotCard extends StatelessWidget {
  const _SpotCard({
    required this.title,
    required this.subtitle,
    required this.loading,
    required this.confirmLabel,
    required this.onConfirm,
    required this.onSave,
  });

  final String? title;
  final String? subtitle;
  final bool loading;
  final String confirmLabel;
  final VoidCallback onConfirm;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final duration = Motion.of(context).essential(MotionTokens.standard);
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: Corners.card,
        boxShadow: const [BoxShadow(color: Color(0x29000000), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.place_rounded, color: scheme.primary),
              const SizedBox(width: Space.md),
              Expanded(
                child: AnimatedSwitcher(
                  duration: duration,
                  layoutBuilder: (current, previous) =>
                      Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  child: Column(
                    key: ValueKey('${loading}_$title'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loading ? 'Finding this spot…' : (title ?? 'Pinned on the map'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium,
                      ),
                      Text(
                        loading ? 'Hold on a second' : (subtitle ?? 'Drag the map to fine-tune'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              BouncyIconButton(
                icon: Icons.star_border_rounded,
                tooltip: 'Save this place',
                onPressed: onSave,
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          RunitButton(
            label: confirmLabel,
            icon: const Icon(Icons.check_rounded),
            burst: false,
            onPressed: onConfirm,
          ),
        ],
      ),
    );
  }
}

/// Teardrop pin with a ground shadow and an optional name bubble.
/// Lifts while the map moves.
class _Pin extends StatelessWidget {
  const _Pin({required this.lifted, this.letter, this.label});

  final bool lifted;
  final String? letter;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final motion = Motion.of(context);
    final text = Theme.of(context).textTheme;
    final duration = motion.essential(const Duration(milliseconds: 260));
    final color = letter == 'A' ? RunitColors.amber : RunitColors.cyprus;
    return SizedBox(
      width: 240,
      height: 150,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          // Shadow on the ground, under the pin tip (at the map centre).
          Positioned(
            bottom: 75 - 4,
            child: AnimatedContainer(
              duration: duration,
              width: lifted ? 10 : 18,
              height: lifted ? 4 : 6,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: lifted ? 0.15 : 0.3),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: duration,
            curve: lifted ? Curves.easeOut : Curves.elasticOut,
            bottom: lifted ? 89 : 75,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: label == null ? 0.6 : 1,
                  duration: duration,
                  curve: Curves.easeOutBack,
                  child: AnimatedOpacity(
                    opacity: label == null ? 0 : 1,
                    duration: duration,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 220),
                      margin: const EdgeInsets.only(bottom: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: RunitColors.cyprus,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        label ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(color: RunitColors.sand, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
                Stack(
                  alignment: const Alignment(0, -0.3),
                  children: [
                    Icon(Icons.location_on_rounded, size: 48, color: color),
                    if (letter != null)
                      Text(letter!,
                          style: text.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Name a spot and keep it for next time.
class SavePlaceSheet extends ConsumerStatefulWidget {
  const SavePlaceSheet({super.key, required this.lat, required this.lng, this.suggestedName});

  final double lat;
  final double lng;
  final String? suggestedName;

  @override
  ConsumerState<SavePlaceSheet> createState() => _SavePlaceSheetState();
}

class _SavePlaceSheetState extends ConsumerState<SavePlaceSheet> {
  final _form = GlobalKey<FormState>();
  final _label = TextEditingController();
  late final _name = TextEditingController(text: widget.suggestedName ?? '');
  final _note = TextEditingController();
  String _icon = 'home';

  static const _quick = [('Home', 'home'), ('Hall', 'hall'), ('Lecture', 'work'), ('Fav joint', 'food')];

  @override
  void dispose() {
    _label.dispose();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) throw const AuthValidationFailed();
    try {
      final saved = await ref.read(placesRepositoryProvider).savePlace(
            label: _label.text,
            name: _name.text,
            note: _note.text,
            icon: _icon,
            lat: widget.lat,
            lng: widget.lng,
          );
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.xl, 0, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Save this place', style: text.headlineSmall),
            const SizedBox(height: Space.lg),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final (label, icon) in _quick)
                  ChoiceChip(
                    avatar: Icon(SavedPlace.iconFor(icon), size: 18),
                    label: Text(label),
                    selected: _label.text == label,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _label.text = label;
                        _icon = icon;
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            RunitTextField(
              controller: _label,
              label: 'Call it',
              icon: SavedPlace.iconFor(_icon),
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              validator: (v) => v.isEmpty ? 'Give it a short name' : null,
            ),
            const SizedBox(height: Space.sm),
            RunitTextField(
              controller: _name,
              label: 'Place (optional)',
              icon: Icons.apartment_rounded,
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: Space.sm),
            RunitTextField(
              controller: _note,
              label: 'Room, floor or landmark (optional)',
              icon: Icons.sticky_note_2_outlined,
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: Space.sm),
            Text('Icon', style: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: Space.xs),
            Row(
              children: [
                for (final icon in SavedPlace.icons)
                  Padding(
                    padding: const EdgeInsets.only(right: Space.xs),
                    child: BouncyIconButton(
                      icon: SavedPlace.iconFor(icon),
                      tooltip: icon,
                      background: icon == _icon ? scheme.primary : scheme.surfaceContainerHigh,
                      color: icon == _icon ? scheme.onPrimary : scheme.onSurfaceVariant,
                      onPressed: () => setState(() => _icon = icon),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.xl),
            RunitButton(label: 'Save place', icon: const Icon(Icons.star_rounded), onPressed: _save),
          ],
        ),
      ),
    );
  }
}
