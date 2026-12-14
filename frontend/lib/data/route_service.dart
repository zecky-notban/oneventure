import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Where the map gets its road geometry.
///
/// The map tiles already come from the network, so a route line is asked of a
/// routing engine instead of being drawn as a straight chord between two
/// points. The default is OSRM's public demo server because it needs no API
/// key; it is a shared demo instance with no uptime or rate-limit guarantee, so
/// point this at a self-hosted OSRM or the project's own backend before
/// shipping. Set it in `frontend/.env` (gitignored) and pass that file at build
/// time:
///
/// ```sh
/// flutter run --dart-define-from-file=.env
/// ```
///
/// A base URL is only configuration. If a provider needs an API key, the key
/// must stay on the server (a backend endpoint that proxies the route request),
/// because anything compiled into the app can be extracted from it.
abstract final class RoutingConfig {
  static const String baseUrl = String.fromEnvironment(
    'ONEVENTURE_ROUTE_BASE',
    defaultValue: 'https://router.project-osrm.org',
  );

  /// Travel mode. The thesis scope is private and rented road vehicles.
  static const String profile = 'driving';
}

/// A driveable path between waypoints.
class RoutePath {
  /// Ordered points along the road, in degrees.
  final List<({double latitude, double longitude})> points;

  /// Road distance covered by [points], in kilometres.
  ///
  /// Not used for the trip estimate, which is deliberately a great-circle
  /// model (see `TripEstimator`); it is here so a caller can show the length of
  /// the route it is actually drawing.
  final double distanceKm;

  final int durationMin;

  const RoutePath({
    required this.points,
    required this.distanceKm,
    required this.durationMin,
  });
}

/// Fetches road geometry for map polylines.
///
/// A waypoint that is not on the road network (a house, a field, a beach) is
/// moved to the nearest driveable point by the engine's `nearest` service, so an
/// off-road start still produces a road-following line instead of a straight
/// chord. Failures are normal — offline, a captive portal, a rate-limited engine
/// — and always end in `null` so the caller can draw no line instead of
/// showing an error over a map that still works.
class RouteService {
  static const Duration timeout = Duration(seconds: 8);

  /// Route requests are keyed by waypoint and kept for the session: the same
  /// trip re-opened, or a rebuild after a bottom sheet closes, should not cost
  /// another request.
  static const int _maxCacheEntries = 48;

  static RouteService? _instance;

  static RouteService get instance => _instance ??= RouteService();

  /// Test seam: swap in a service backed by a mock transport.
  @visibleForTesting
  static set debugInstance(RouteService? service) => _instance = service;

  final String baseUrl;
  final http.Client _client;
  final Map<String, RoutePath> _cache = {};

  /// Nearest-road answers, keyed by the coordinate they were asked for.
  final Map<String, ({double latitude, double longitude})> _snapped = {};

  RouteService({this.baseUrl = RoutingConfig.baseUrl, http.Client? client})
      : _client = client ?? http.Client();

  /// The road path through [waypoints], or null when no engine answered.
  Future<RoutePath?> route(
    List<({double latitude, double longitude})> waypoints,
  ) async {
    if (waypoints.length < 2) return null;

    final key = _keyFor(waypoints);
    final cached = _cache[key];
    if (cached != null) return cached;

    final path = await _fetch(waypoints);
    if (path != null) {
      if (_cache.length >= _maxCacheEntries) _cache.remove(_cache.keys.first);
      _cache[key] = path;
    }
    return path;
  }

  void clearCache() {
    _cache.clear();
    _snapped.clear();
  }

  static String _keyFor(List<({double latitude, double longitude})> waypoints) =>
      waypoints
          .map((p) =>
              '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}')
          .join(';');

  /// Routes through [waypoints], snapping them onto the road network first when
  /// the engine refuses the exact coordinates.
  ///
  /// A device is often **not** on a road — a house, a farm, a beach, a parking
  /// lot — and OSRM answers `NoRoute` for such a waypoint, which used to end in
  /// a straight line. Instead the engine's own `nearest` service is asked for
  /// the closest driveable point and the route is retried from there, so an
  /// off-road start still gets a line that follows the roads. The snapped
  /// geometry is what is returned: the drawn line stays entirely on the road
  /// network, and the GPS marker simply sits beside it.
  Future<RoutePath?> _fetch(
    List<({double latitude, double longitude})> waypoints,
  ) async {
    final direct = await _request(waypoints);
    if (direct != null) return direct;

    final snappedOrigin = await nearestRoad(waypoints.first);
    if (snappedOrigin != null) {
      final retried = await _request([
        snappedOrigin,
        ...waypoints.skip(1),
      ]);
      if (retried != null) return retried;
    }

    // The stops themselves can be off the network too (a beach, a trailhead),
    // so snap every waypoint before giving up on a road route.
    final snapped = <({double latitude, double longitude})>[];
    for (final point in waypoints) {
      final nearest = point == waypoints.first
          ? snappedOrigin ?? await nearestRoad(point)
          : await nearestRoad(point);
      if (nearest == null) return null;
      snapped.add(nearest);
    }
    return _request(snapped);
  }

  /// Moves [point] onto the closest road the engine can drive on.
  ///
  /// Returns the snapped coordinate, or null when no engine answered — the
  /// caller then draws no line. Results are cached because
  /// the map re-asks for the same origin while it moves slowly.
  Future<({double latitude, double longitude})?> nearestRoad(
    ({double latitude, double longitude}) point,
  ) async {
    if (point.latitude.isNaN || point.longitude.isNaN) return null;

    final key = _keyFor([point]);
    if (_snapped.containsKey(key)) return _snapped[key];

    // OSRM speaks lon,lat — the opposite order to everything else in the app.
    final uri = Uri.parse(
      '$baseUrl/nearest/v1/${RoutingConfig.profile}/${point.longitude},${point.latitude}',
    ).replace(queryParameters: const {'number': '1'});

    ({double latitude, double longitude})? snapped;
    try {
      final response = await _client.get(uri).timeout(timeout);
      if (response.statusCode == 200) snapped = _parseNearest(response.body);
    } on TimeoutException {
      snapped = null;
    } on http.ClientException {
      snapped = null;
    } on FormatException {
      snapped = null;
    }

    if (snapped != null) {
      if (_snapped.length >= _maxCacheEntries) _snapped.remove(_snapped.keys.first);
      _snapped[key] = snapped;
    }
    return snapped;
  }

  /// One `/route` attempt, with no snapping.
  Future<RoutePath?> _request(
    List<({double latitude, double longitude})> waypoints,
  ) async {
    if (waypoints.length < 2) return null;

    final coords = waypoints
        .map((p) => '${p.longitude},${p.latitude}')
        .join(';');
    final uri = Uri.parse('$baseUrl/route/v1/${RoutingConfig.profile}/$coords')
        .replace(queryParameters: const {
      'overview': 'full',
      'geometries': 'geojson',
      'steps': 'false',
    });

    try {
      final response = await _client.get(uri).timeout(timeout);
      if (response.statusCode != 200) return null;
      return _parse(response.body);
    } on TimeoutException {
      return null;
    } on http.ClientException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// Reads OSRM's `/nearest` answer: the closest driveable coordinate.
  static ({double latitude, double longitude})? _parseNearest(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['code'] != null && decoded['code'] != 'Ok') return null;
    final waypoints = decoded['waypoints'];
    if (waypoints is! List || waypoints.isEmpty) return null;
    final waypoint = waypoints.first;
    if (waypoint is! Map<String, dynamic>) return null;
    final location = waypoint['location'];
    if (location is! List || location.length < 2) return null;
    final lon = location[0];
    final lat = location[1];
    if (lon is! num || lat is! num) return null;
    return (latitude: lat.toDouble(), longitude: lon.toDouble());
  }

  /// Reads OSRM's GeoJSON route into ordered latitude/longitude points.
  static RoutePath? _parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final routes = decoded['routes'];
    if (routes is! List || routes.isEmpty) return null;
    final route = routes.first;
    if (route is! Map<String, dynamic>) return null;

    final geometry = route['geometry'];
    if (geometry is! Map<String, dynamic>) return null;
    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) return null;

    final points = <({double latitude, double longitude})>[];
    for (final pair in coordinates) {
      if (pair is! List || pair.length < 2) return null;
      final lon = pair[0];
      final lat = pair[1];
      if (lon is! num || lat is! num) return null;
      points.add((latitude: lat.toDouble(), longitude: lon.toDouble()));
    }

    final metres = route['distance'];
    final seconds = route['duration'];
    return RoutePath(
      points: points,
      distanceKm: metres is num ? metres / 1000 : 0,
      durationMin: seconds is num ? (seconds / 60).round() : 0,
    );
  }
}
