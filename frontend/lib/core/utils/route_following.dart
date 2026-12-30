/// Side-effect free routing helpers.
library;

import 'dart:math' as math;

import '../../data/models.dart';

const double _earthRadiusM = 6371008.8;

typedef Waypoint = ({double latitude, double longitude});

double _radians(double degrees) => degrees * math.pi / 180.0;

double distanceBetweenMeters(Waypoint a, Waypoint b) {
  final dLat = _radians(b.latitude - a.latitude);
  final dLon = _radians(b.longitude - a.longitude);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_radians(a.latitude)) *
          math.cos(_radians(b.latitude)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * _earthRadiusM * math.asin(math.min(1, math.sqrt(h)));
}

/// Walks road geometry from the routing engine, or straight chords when none answered.
class SimPath {
  /// Ordered road points, in degrees.
  final List<Waypoint> points;

  final List<double> _cumulative;

  SimPath(this.points) : _cumulative = _accumulate(points);

  double get totalMeters => _cumulative.last;

  /// Returns null for fewer than two points.
  static SimPath? fromPoints(List<Waypoint> points) {
    if (points.length < 2) return null;
    return SimPath(points);
  }

  static List<double> _accumulate(List<Waypoint> points) {
    final cumulative = <double>[0];
    for (var i = 1; i < points.length; i++) {
      cumulative.add(
        cumulative.last + distanceBetweenMeters(points[i - 1], points[i]),
      );
    }
    return cumulative;
  }

  Waypoint positionAt(double meters) {
    if (meters <= 0) return points.first;
    if (meters >= totalMeters) return points.last;
    var i = 1;
    while (_cumulative[i] < meters) {
      i++;
    }
    final segmentStart = points[i - 1];
    final segmentEnd = points[i];
    final segmentLength = _cumulative[i] - _cumulative[i - 1];
    if (segmentLength <= 0) return segmentEnd;
    final t = (meters - _cumulative[i - 1]) / segmentLength;
    return (
      latitude:
          segmentStart.latitude + (segmentEnd.latitude - segmentStart.latitude) * t,
      longitude:
          segmentStart.longitude + (segmentEnd.longitude - segmentStart.longitude) * t,
    );
  }
}

class RouteFuelStop {
  final Destination station;

  final double alongMeters;

  final double offsetMeters;

  const RouteFuelStop({
    required this.station,
    required this.alongMeters,
    required this.offsetMeters,
  });
}

/// Stations within [corridorMeters] of [path], ordered by distance along it;
/// local equirectangular projection is accurate at district scale.
List<RouteFuelStop> fuelStopsNearRoute({
  required List<Waypoint> path,
  required Iterable<Destination> stations,
  double corridorMeters = 800,
}) {
  if (path.length < 2) return const [];
  final cumulative = _accumulateMeters(path);
  final stops = <RouteFuelStop>[];
  for (final station in stations) {
    final point = (latitude: station.latitude, longitude: station.longitude);
    var best = _Best(along: 0, offset: double.infinity);
    for (var i = 1; i < path.length; i++) {
      final projection = _projectOnSegment(path[i - 1], path[i], point);
      final along = cumulative[i - 1] + projection.alongMeters;
      if (projection.offsetMeters < best.offset) {
        best = _Best(along: along, offset: projection.offsetMeters);
      }
    }
    if (best.offset <= corridorMeters) {
      stops.add(
        RouteFuelStop(
          station: station,
          alongMeters: best.along,
          offsetMeters: best.offset,
        ),
      );
    }
  }
  stops.sort((a, b) => a.alongMeters.compareTo(b.alongMeters));
  return stops;
}

class _Best {
  final double along;
  final double offset;
  const _Best({required this.along, required this.offset});
}

List<double> _accumulateMeters(List<Waypoint> path) {
  final cumulative = <double>[0];
  for (var i = 1; i < path.length; i++) {
    cumulative.add(
      cumulative.last + distanceBetweenMeters(path[i - 1], path[i]),
    );
  }
  return cumulative;
}

class _Projection {
  final double alongMeters;
  final double offsetMeters;
  const _Projection({required this.alongMeters, required this.offsetMeters});
}

_Projector _equirectangular(Waypoint origin) => _Projector(origin);

class _Projector {
  final Waypoint origin;
  static const double _metersPerDegreeLat = 110574;
  // Single longitude scale per segment is plenty at district scale.
  late final double _metersPerDegreeLon =
      111320 * math.cos(_radians(origin.latitude));

  _Projector(this.origin);

  ({double x, double y}) toMeters(Waypoint point) => (
        x: (point.longitude - origin.longitude) * _metersPerDegreeLon,
        y: (point.latitude - origin.latitude) * _metersPerDegreeLat,
      );
}

_Projection _projectOnSegment(Waypoint start, Waypoint end, Waypoint point) {
  final projector = _equirectangular(start);
  final a = projector.toMeters(start);
  final b = projector.toMeters(end);
  final p = projector.toMeters(point);

  final abx = b.x - a.x;
  final aby = b.y - a.y;
  final lengthSquared = abx * abx + aby * aby;
  if (lengthSquared <= 0) {
    final offset = math.sqrt((p.x - a.x) * (p.x - a.x) + (p.y - a.y) * (p.y - a.y));
    return _Projection(alongMeters: 0, offsetMeters: offset);
  }
  var t = ((p.x - a.x) * abx + (p.y - a.y) * aby) / lengthSquared;
  t = t.clamp(0.0, 1.0);
  final footX = a.x + abx * t;
  final footY = a.y + aby * t;
  final offset = math.sqrt((p.x - footX) * (p.x - footX) + (p.y - footY) * (p.y - footY));
  final along = math.sqrt(footX * footX + footY * footY);
  return _Projection(alongMeters: along, offsetMeters: offset);
}
