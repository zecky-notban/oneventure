import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../theme/app_colors.dart';
import 'district_bounds.dart';

/// oneVenture's map: OpenFreeMap vector tiles through MapLibre, locked to the
/// district, with the team's curated places drawn as annotations.
///
/// What changed and why it is faster than the renderer this replaced:
///
///  * Tiles come from the network and are rasterised on the GPU. The old stack
///    walked a spatial index and traced `Path`s on the CPU for every frame,
///    which is what made panning stutter over dense areas.
///  * Only the dozen-odd tiles on screen exist at any moment, so there is no
///    per-frame cost proportional to how much of the district is visible.
///  * Curated places are annotations in the GL scene, not Flutter widgets over
///    a platform view. Flutter widgets on top of a map visibly lag it while
///    scrolling, because each frame has to cross the platform-view boundary.
///
/// The camera cannot leave [DistrictBounds], so there is no void to pan into.
class OneVentureMap extends StatefulWidget {
  /// Curated places, from `GET /places`.
  final List<MapPlace> places;

  /// App-owned markers (the Track route), which have no place record.
  final List<MapMarkerOverlay> markers;

  /// App-owned route lines, e.g. current position to the selected destination.
  final List<MapLineOverlay> lines;

  final ValueChanged<MapPlace>? onPlaceTap;
  final ValueChanged<MapMarkerOverlay>? onMarkerTap;

  /// Camera target on first frame. Defaults to the whole district.
  final ({double latitude, double longitude, double zoom})? initialCamera;

  /// Called after the camera settles, with the visible geographic box. Explore
  /// uses this to load only the POIs inside the viewport instead of the whole
  /// district on every frame.
  final ValueChanged<MapViewport>? onViewportChanged;

  /// Called when the user taps bare map surface — not an annotation. The
  /// location picker uses this to drop a pin exactly where the user tapped.
  /// Annotation taps keep going to [onPlaceTap]/[onMarkerTap].
  final void Function(double latitude, double longitude)? onMapTap;

  final bool interactive;

  /// Child widgets drawn over the map. A platform view cannot contain Flutter
  /// children, so controls and selection cards go here in a `Stack`.
  final Widget? overlay;

  /// Replaces the native map surface.
  ///
  /// [MapLibreMap] is a platform view backed by a method channel, so it cannot
  /// be constructed in a widget test — the channel is never initialised and
  /// the widget throws on dispose. Tests install a painted placeholder here so
  /// the rest of the screen (navigation, cards, overlays) stays under test
  /// instead of every test that happens to touch a map failing.
  static WidgetBuilder? debugSurfaceBuilder;

  const OneVentureMap({
    super.key,
    this.places = const [],
    this.markers = const [],
    this.lines = const [],
    this.onPlaceTap,
    this.onMarkerTap,
    this.initialCamera,
    this.onViewportChanged,
    this.onMapTap,
    this.interactive = true,
    this.overlay,
  });

  @override
  State<OneVentureMap> createState() => OneVentureMapState();
}

class OneVentureMapState extends State<OneVentureMap> {
  static const String _styleAsset = 'assets/map/style/oneventure_light.json';

  /// Halo behind curated labels, so a name stays readable over a pale road or
  /// a busy photograph. Warm paper rather than a dark outline.
  static const Color _labelHalo = Color(0xE6FFF9FB);

  MapLibreMapController? _controller;

  /// Places whose annotations are currently on the map, so they can be removed
  /// and re-added when the curated list changes. Re-adding everything on each
  /// rebuild would flicker the whole district.
  final List<Symbol> _placeSymbols = [];
  final List<Circle> _markerCircles = [];
  final List<Line> _routeLines = [];

  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void didUpdateWidget(OneVentureMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_samePlaces(oldWidget.places, widget.places)) {
      unawaited(_syncPlaces());
    }
    if (!_sameMarkers(oldWidget.markers, widget.markers)) {
      unawaited(_syncMarkers());
    }
    if (!_sameLines(oldWidget.lines, widget.lines)) {
      unawaited(_syncLines());
    }
  }

  @override
  void dispose() {
    _controller = null;
    super.dispose();
  }

  /// Moves the camera, if the map has finished loading.
  bool flyTo(double latitude, double longitude, {double? zoom}) {
    final controller = _controller;
    if (controller == null) return false;
    unawaited(controller.moveCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(latitude, longitude),
        zoom ?? DistrictBounds.minZoom + 3,
      ),
    ));
    return true;
  }

  /// Widget-test hook: simulates a tap on the map surface at a coordinate.
  ///
  /// The native map is a platform view that cannot be constructed under the
  /// test binding (tests stub it with [debugSurfaceBuilder]), so a test cannot
  /// tap the real surface. This calls [OneVentureMap.onMapTap] directly, which is
  /// everything the picker needs from a tap.
  @visibleForTesting
  void debugTapAt(double latitude, double longitude) {
    widget.onMapTap?.call(latitude, longitude);
  }

  void _onMapCreated(MapLibreMapController controller) {
    _controller = controller;
    controller.onSymbolTapped.add(_onSymbolTapped);
    controller.onCircleTapped.add(_onCircleTapped);
  }

  /// Annotations are added here rather than in [_onMapCreated].
  ///
  /// `onMapCreated` fires while the style is still loading, and `addSymbol` /
  /// `addCircle` against an unloaded style are dropped on the native side — the
  /// map would come up with cartography but no labels or markers.
  void _onStyleLoaded() {
    if (!mounted) return;
    unawaited(_syncPlaces());
    unawaited(_syncMarkers());
    unawaited(_syncLines());
    unawaited(_emitViewport());
  }

  void _onCameraIdle() {
    unawaited(_emitViewport());
  }

  /// Reports the visible box after the camera settles. `getVisibleRegion` is
  /// asynchronous because it crosses the platform channel; failures are
  /// ignored so a transient channel error never breaks panning.
  Future<void> _emitViewport() async {
    final controller = _controller;
    final listener = widget.onViewportChanged;
    if (controller == null || listener == null) return;
    try {
      final bounds = await controller.getVisibleRegion();
      if (!mounted) return;
      listener(MapViewport(
        south: bounds.southwest.latitude,
        west: bounds.southwest.longitude,
        north: bounds.northeast.latitude,
        east: bounds.northeast.longitude,
      ));
    } catch (_) {
      // The platform view may not be ready yet; the next camera idle retries.
    }
  }

  void _onSymbolTapped(Symbol symbol) {
    final place = _placeFor(symbol);
    if (place != null) widget.onPlaceTap?.call(place);
  }

  void _onCircleTapped(Circle circle) {
    final marker = _markerFor(circle);
    if (marker != null) widget.onMarkerTap?.call(marker);
  }

  MapPlace? _placeFor(Symbol symbol) {
    // `data` is what the caller passed to addSymbol; the id is a random string
    // generated by the plugin, so it cannot be the lookup key.
    final id = symbol.data?['placeId'];
    if (id is! String) return null;
    for (final place in widget.places) {
      if (place.id == id) return place;
    }
    return null;
  }

  MapMarkerOverlay? _markerFor(Circle circle) {
    final id = circle.data?['markerId'];
    if (id is! String) return null;
    for (final marker in widget.markers) {
      if (marker.id == id) return marker;
    }
    return null;
  }

  /// Rebuilds the curated-place annotations.
  ///
  /// Zoom gating is applied in Dart rather than with style expressions because
  /// each place carries its own min/max zoom, which is an editorial decision per
  /// place. Filtering here means a hidden place costs nothing at render time.
  Future<void> _syncPlaces() async {
    final controller = _controller;
    if (controller == null) return;

    // Resolved before the first await so no context is used across an async
    // gap while the symbol batch is being pushed to the platform view.
    final townColor = context.appColors.textPrimary.toHexStringRGB();

    await controller.removeSymbols(_placeSymbols);
    _placeSymbols.clear();

    for (final place in widget.places) {
      final symbol = await controller.addSymbol(
        SymbolOptions(
          geometry: LatLng(place.latitude, place.longitude),
          textField: place.label,
          textSize: place.isTown ? 13 : 11,
          textColor: place.isTown ? townColor : place.color.toHexStringRGB(),
          textHaloColor: _labelHalo.toHexStringRGB(),
          textHaloWidth: 1.4,
          textHaloBlur: 0.4,
          // MapLibre takes these as style-spec strings, not enums.
          textAnchor: 'top',
          textOffset: const Offset(0, 0.55),
          textMaxWidth: 9,
          textJustify: 'center',
          // Towns sit under the street names they are made of; heritage points
          // sit above everything so a curated detail is never buried.
          zIndex: place.isTown ? 1 : 10,
        ),
        {'placeId': place.id, 'minZoom': place.minZoom, 'maxZoom': place.maxZoom},
      );
      _placeSymbols.add(symbol);
    }
  }

  Future<void> _syncMarkers() async {
    final controller = _controller;
    if (controller == null) return;

    // Captured before the awaits, like _syncPlaces above.
    final markerStroke = context.appColors.background.toHexStringRGB();

    await controller.removeCircles(_markerCircles);
    _markerCircles.clear();

    for (final marker in widget.markers) {
      final circle = await controller.addCircle(
        CircleOptions(
          geometry: LatLng(marker.latitude, marker.longitude),
          circleRadius: marker.selected ? 9 : 7,
          circleColor: marker.color.toHexStringRGB(),
          circleStrokeWidth: marker.selected ? 2.5 : 0,
          circleStrokeColor: markerStroke,
        ),
        {'markerId': marker.id},
      );
      _markerCircles.add(circle);
    }
  }

  static bool _samePlaces(List<MapPlace> a, List<MapPlace> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameMarkers(List<MapMarkerOverlay> a, List<MapMarkerOverlay> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _syncLines() async {
    final controller = _controller;
    if (controller == null) return;

    await controller.removeLines(_routeLines);
    _routeLines.clear();

    for (final line in widget.lines) {
      final route = await controller.addLine(
        LineOptions(
          geometry: [
            for (final point in line.points)
              LatLng(point.latitude, point.longitude),
          ],
          lineColor: line.color.toHexStringRGB(),
          lineWidth: line.width,
          lineOpacity: 0.9,
          lineJoin: 'round',
        ),
        {'lineId': line.id},
      );
      _routeLines.add(route);
    }
  }

  static bool _sameLines(List<MapLineOverlay> a, List<MapLineOverlay> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      // One frame before the platform view exists. Painting the backdrop avoids
      // a white flash on cold start, which reads as a broken screen.
      return ColoredBox(color: context.appColors.background);
    }

    final initial = widget.initialCamera;
    final surface = OneVentureMap.debugSurfaceBuilder;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (surface != null)
          Builder(builder: surface)
        else
          MapLibreMap(
          styleString: _styleAsset,
          initialCameraPosition: CameraPosition(
            target: initial == null
                ? DistrictBounds.center
                : LatLng(initial.latitude, initial.longitude),
            zoom: initial?.zoom ?? DistrictBounds.minZoom,
          ),
          // No `cameraTargetBounds` here. The district box is only ~20 x 44 km,
          // but `minZoom` (9.5) frames roughly 120 km of it on a phone. Those two
          // constraints are mutually unsatisfiable: to keep the viewport inside
          // a 20 km box, MapLibre zooms in to ~12.1 to make the box fill the
          // screen, and from there every pan would push the viewport outside the
          // box, so it rejects the gesture. The map looked fine and then would
          // not move at all. Zoom limits alone keep the view in a sane range
          // while leaving panning to the user.
          minMaxZoomPreference: const MinMaxZoomPreference(
            DistrictBounds.minZoom,
            DistrictBounds.maxZoom,
          ),
          onMapCreated: _onMapCreated,
          // Annotations may only be added once the style is loaded; adding them
          // in `onMapCreated` races the style load and silently drops them.
          onStyleLoadedCallback: _onStyleLoaded,
          onMapClick: widget.onMapTap == null
              ? null
              : (point, coordinates) =>
                    widget.onMapTap!(coordinates.latitude, coordinates.longitude),
          onCameraIdle: widget.onViewportChanged == null ? null : _onCameraIdle,
          attributionButtonPosition: AttributionButtonPosition.bottomLeft,
          logoEnabled: false,
          rotateGesturesEnabled: false,
          scrollGesturesEnabled: widget.interactive,
          zoomGesturesEnabled: widget.interactive,
          tiltGesturesEnabled: false,
          compassEnabled: false,
          // Without this, a map that sits inside a vertical scroll view (Track
          // puts it in a ListView) loses every drag to the ancestor: both
          // recognisers enter the arena, the ListView's vertical drag wins, and
          // the map never pans. An eager recogniser claims the pointer as soon
          // as it touches the map, so the map pans and the list scrolls from
          // everywhere else on the screen.
          gestureRecognizers: widget.interactive
              ? <Factory<OneSequenceGestureRecognizer>>{
                  Factory<OneSequenceGestureRecognizer>(
                    EagerGestureRecognizer.new,
                  ),
                }
              : null,
        ),
        if (widget.overlay != null) widget.overlay!,
      ],
    );
  }
}

/// The geographic box currently visible on the map, in degrees.
///
/// Deliberately small and plain: Explore passes it straight to the backend's
/// bbox filter, which clamps it to the First District.
class MapViewport {
  final double south;
  final double west;
  final double north;
  final double east;

  const MapViewport({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  bool get isValid => south < north && west < east;

  @override
  bool operator ==(Object other) =>
      other is MapViewport &&
      other.south == south &&
      other.west == west &&
      other.north == north &&
      other.east == east;

  @override
  int get hashCode => Object.hash(south, west, north, east);
}

/// Flattened marker for the Track route, kept separate from the curated places
/// because a waypoint is a trip fact, not an editorial decision.
class MapMarkerOverlay {
  final String id;

  /// Degrees, not the old renderer's normalised 0..1 world coordinates.
  /// Normalised space was tied to the offline asset's clip box and had to be
  /// recomputed whenever that changed — which is exactly the bug that left the
  /// Track card framing a mountainside. Degrees are what the tiles, the GPS and
  /// the backend all speak.
  final double latitude;
  final double longitude;

  final String label;
  final Color color;
  final bool selected;

  const MapMarkerOverlay({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.label,
    this.color = const Color(0xFFC42A61),
    this.selected = false,
  });

  @override
  bool operator ==(Object other) =>
      other is MapMarkerOverlay &&
      other.id == id &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.label == label &&
      other.selected == selected;

  @override
  int get hashCode => Object.hash(id, latitude, longitude, label, selected);
}

/// A polyline drawn over the map, used by Track for the route to a destination.
class MapLineOverlay {
  final String id;
  final List<({double latitude, double longitude})> points;
  final Color color;
  final double width;

  const MapLineOverlay({
    required this.id,
    required this.points,
    this.color = const Color(0xFFC42A61),
    this.width = 3,
  });

  @override
  bool operator ==(Object other) {
    if (other is! MapLineOverlay) return false;
    if (other.id != id ||
        other.color != color ||
        other.width != width ||
        other.points.length != points.length) {
      return false;
    }
    for (var i = 0; i < points.length; i++) {
      if (other.points[i] != points[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(id, color, width, Object.hashAll(points));
}

/// A curated place from `GET /places`.
@immutable
class MapPlace {
  final String id;
  final String name;

  /// What is drawn on the map. Deliberately separate from [name]: the label is
  /// an editorial choice and does not have to match the name used elsewhere.
  final String label;

  final double latitude;
  final double longitude;
  final String kind;
  final String? town;
  final String? note;
  final double minZoom;
  final double maxZoom;
  final Color color;

  const MapPlace({
    required this.id,
    required this.name,
    required this.label,
    required this.latitude,
    required this.longitude,
    this.kind = 'custom',
    this.town,
    this.note,
    this.minZoom = 11,
    this.maxZoom = 18,
    this.color = const Color(0xFFC42A61),
  });

  /// Towns get the larger, brighter treatment so the settlement hierarchy is
  /// readable without zooming.
  bool get isTown => kind == 'town';

  factory MapPlace.fromJson(Map<String, dynamic> json) {
    return MapPlace(
      id: json['id'] as String,
      name: json['name'] as String,
      label: (json['label'] as String?) ?? (json['name'] as String),
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      kind: (json['kind'] as String?) ?? 'custom',
      town: json['town'] as String?,
      note: json['note'] as String?,
      minZoom: (json['min_zoom'] as num?)?.toDouble() ?? 11,
      maxZoom: (json['max_zoom'] as num?)?.toDouble() ?? 18,
      color: _parseHexColor(json['color'] as String?),
    );
  }

  static Color _parseHexColor(String? hex) {
    const fallback = Color(0xFFC42A61);
    if (hex == null) return fallback;
    var value = hex.replaceFirst('#', '');
    if (value.length == 6) value = 'FF$value';
    if (value.length != 8) return fallback;
    final parsed = int.tryParse(value, radix: 16);
    if (parsed == null) return fallback;
    // Channel-by-channel rather than `Color(int)`: which component that int
    // means has changed between Flutter releases, and getting it wrong turns
    // #RRGGBBAA into transparent red instead of a translucent colour.
    return Color.fromARGB(
      (parsed >> 24) & 0xFF,
      (parsed >> 16) & 0xFF,
      (parsed >> 8) & 0xFF,
      parsed & 0xFF,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MapPlace &&
      other.id == id &&
      other.name == name &&
      other.label == label &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.kind == kind &&
      other.town == town &&
      other.note == note &&
      other.minZoom == minZoom &&
      other.maxZoom == maxZoom &&
      other.color == color;

  @override
  int get hashCode => Object.hash(
      id, name, label, latitude, longitude, kind, town, note, minZoom, maxZoom, color);
}