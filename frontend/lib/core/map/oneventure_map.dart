import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../theme/app_colors.dart';
import 'district_bounds.dart';

/// oneVenture's map: OpenFreeMap vector tiles via MapLibre, locked to [DistrictBounds], with curated places as annotations.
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

  /// Called after the camera settles with the visible geographic box, so Explore loads only viewport POIs.
  final ValueChanged<MapViewport>? onViewportChanged;

  /// Called when the user taps bare map surface, not an annotation; annotation taps keep going to [onPlaceTap]/[onMarkerTap].
  final void Function(double latitude, double longitude)? onMapTap;

  final bool interactive;

  /// Child widgets drawn over the map; a platform view cannot contain Flutter children, so controls go here.
  final Widget? overlay;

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

  /// Halo behind curated labels so names stay readable over pale roads; warm paper rather than dark outline.
  static const Color _labelHalo = Color(0xE6FFF9FB);

  MapLibreMapController? _controller;

  /// Currently added place annotations, tracked so changes remove/re-add instead of flickering the whole district.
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

  void _onMapCreated(MapLibreMapController controller) {
    _controller = controller;
    controller.onSymbolTapped.add(_onSymbolTapped);
    controller.onCircleTapped.add(_onCircleTapped);
  }

  /// Adds annotations after style load; `addSymbol`/`addCircle` called from `onMapCreated` are dropped before the style finishes.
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

  /// Reports the visible box after the camera settles; platform-channel failures are ignored so panning never breaks.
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
    // `data` is what addSymbol received; the plugin-generated id is random and cannot be the lookup key.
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

  /// Rebuilds curated-place annotations; per-place zoom gating happens in Dart so hidden places cost nothing at render time.
  Future<void> _syncPlaces() async {
    final controller = _controller;
    if (controller == null) return;

    // Resolved before the first await so no context is used across an async gap.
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
          // Towns sit under street names; heritage points sit above so curated detail is never buried.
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
      // One frame before the platform view exists; painting the backdrop avoids a white flash on cold start.
      return ColoredBox(color: context.appColors.background);
    }

    final initial = widget.initialCamera;
    return Stack(
      fit: StackFit.expand,
      children: [
        MapLibreMap(
          styleString: _styleAsset,
          initialCameraPosition: CameraPosition(
            target: initial == null
                ? DistrictBounds.center
                : LatLng(initial.latitude, initial.longitude),
            zoom: initial?.zoom ?? DistrictBounds.minZoom,
          ),
          // No `cameraTargetBounds`: the ~20x44 km box and minZoom 9.5 (~120 km view) are unsatisfiable, making MapLibre reject every pan.
          minMaxZoomPreference: const MinMaxZoomPreference(
            DistrictBounds.minZoom,
            DistrictBounds.maxZoom,
          ),
          onMapCreated: _onMapCreated,
          // Must wait for style load; adding in `onMapCreated` silently drops annotations.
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
          // Eager recognizer claims the pointer so the map pans inside a vertical ListView instead of losing drags to the list.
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

/// Geographic box currently visible on the map, passed to the backend bbox filter.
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

/// Flattened marker for the Track route, separate from curated places because a waypoint is a trip fact.
class MapMarkerOverlay {
  final String id;

  /// Degrees, not the old renderer's normalised world coordinates tied to the offline asset's clip box.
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

  /// Drawn label; separate from [name] because the label is an editorial choice.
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

  /// Towns get the larger, brighter treatment so the settlement hierarchy reads without zooming.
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
    // Build channel-by-channel rather than `Color(int)`: its component order has changed between Flutter releases.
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