import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Defaults to OSRM's public demo server (no API key, no uptime guarantee);
/// override in `frontend/.env` at build time, and keep any API key server-side
/// since anything compiled into the app can be extracted.
abstract final class RoutingConfig {
  static const String baseUrl = String.fromEnvironment(
    'ONEVENTURE_ROUTE_BASE',
    defaultValue: 'https://router.project-osrm.org',
  );

  /// Driving only: the thesis scope is private and rented road vehicles.
  static const String profile = 'driving';
}

class RoutePath {
  /// Latitude/longitude in degrees.
  final List<({double latitude, double longitude})> points;

  /// Road distance in km; not used for the trip estimate, which is a great-circle model.
  final double distanceKm;

  final int durationMin;

  const RoutePath({
    required this.points,
    required this.distanceKm,
    required this.durationMin,
  });
}

/// Draws road-following route lines, snapping off-road waypoints; failures return null so the map still works.
class RouteService {
  static const Duration timeout = Duration(seconds: 8);

  /// Kept per session so reopening a trip does not cost another request.
  static const int _maxCacheEntries = 48;

  static RouteService? _instance;

  static RouteService get instance => _instance ??= RouteService();

  final String baseUrl;
  final http.Client _client;
  final Map<String, RoutePath> _cache = {};

  final Map<String, ({double latitude, double longitude})> _snapped = {};

  RouteService({this.baseUrl = RoutingConfig.baseUrl, http.Client? client})
      : _client = client ?? http.Client();

  /// Returns null when no engine answered.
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

  static String _keyFor(List<({double latitude, double longitude})> waypoints) =>
      waypoints
          .map((p) =>
              '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}')
          .join(';');

  /// Snaps waypoints via the engine's `nearest` service when OSRM refuses them, so off-road starts still follow roads.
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

    // Stops can be off-road too, so snap every waypoint before giving up.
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

  /// Snaps [point] to the nearest driveable road (cached: the map re-asks for the same origin); null when no engine answered.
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
