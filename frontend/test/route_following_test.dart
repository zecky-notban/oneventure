import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/data/models.dart';
import 'package:oneventure/core/utils/route_following.dart';

void main() {
  group('SimPath', () {
    test('a path under two points is not walkable', () {
      expect(
        SimPath.fromPoints(const [
          (latitude: 17.5747, longitude: 120.3869),
        ]),
        isNull,
      );
    });

    test('walking advances along the path and clamps at both ends', () {
      // A straight ~1.11 km south-north line (0.01 degrees of latitude).
      final path = SimPath.fromPoints(const [
        (latitude: 17.5700, longitude: 120.3869),
        (latitude: 17.5800, longitude: 120.3869),
      ])!;

      expect(path.totalMeters, closeTo(1111.95, 1));

      final start = path.positionAt(0);
      expect(start.latitude, 17.5700);

      final half = path.positionAt(path.totalMeters / 2);
      expect(half.latitude, closeTo(17.5750, 1e-6));
      expect(half.longitude, 120.3869);

      // Clamped beyond both ends.
      expect(path.positionAt(-5).latitude, 17.5700);
      expect(path.positionAt(1e9).latitude, 17.5800);
    });

    test('walking a dogleg turns at the corner instead of cutting it', () {
      // Two ~1.11 km legs forming an L.
      final path = SimPath.fromPoints(const [
        (latitude: 17.5700, longitude: 120.3869),
        (latitude: 17.5800, longitude: 120.3869),
        (latitude: 17.5800, longitude: 120.3979),
      ])!;

      // 0.01 deg of latitude plus 0.011 deg of longitude at Vigan's latitude.
      expect(path.totalMeters, closeTo(2278.0, 2));

      // Halfway is just past the corner (the legs are unequal), so the walk
      // turned north-then-east instead of cutting across the open field.
      final half = path.positionAt(path.totalMeters / 2);
      expect(half.latitude, closeTo(17.5800, 1e-6));
      expect(
        half.longitude,
        inExclusiveRange(120.3869, 120.3890),
      );
    });

    test('monotonic steps never move backwards', () {
      final path = SimPath.fromPoints(const [
        (latitude: 17.5747, longitude: 120.3869),
        (latitude: 17.5800, longitude: 120.3900),
        (latitude: 17.5891, longitude: 120.3897),
      ])!;
      var previous = path.positionAt(0);
      for (var meters = 0.0; meters < path.totalMeters; meters += 50) {
        final next = path.positionAt(meters);
        expect(
          distanceBetweenMeters(previous, next),
          lessThan(55),
          reason: 'step $meters jumped',
        );
        previous = next;
      }
    });
  });

  group('fuelStopsNearRoute', () {
    final highway = [
      (latitude: 17.5747, longitude: 120.3869), // Vigan
      (latitude: 17.6280, longitude: 120.3980), // Magsingal
    ];

    Destination station(
      String name,
      double latitude,
      double longitude, {
      double? price = 62.5,
    }) {
      return Destination(
        id: name,
        name: name,
        category: 'Gas Station',
        town: 'District',
        latitude: latitude,
        longitude: longitude,
        fuelPricePhp: price,
      );
    }

    test('stations inside the corridor are returned in route order', () {
      final stops = fuelStopsNearRoute(
        path: highway,
        stations: [
          station('Near', 17.6000, 120.3918), // ~350 m off the chord
          station('Far', 17.6000, 120.4500), // ~5 km off
        ],
      );

      expect(stops, hasLength(1));
      expect(stops.single.station.name, 'Near');
      expect(stops.single.alongMeters, greaterThan(0));
      expect(stops.single.alongMeters, lessThan(6000));
      expect(stops.single.offsetMeters, lessThan(800));
    });

    test('results are ordered by how far along the route they sit', () {
      final stops = fuelStopsNearRoute(
        path: highway,
        stations: [
          station('Late', 17.6250, 120.3970),
          station('Early', 17.5800, 120.3875),
        ],
      );

      expect(stops, hasLength(2));
      expect(stops.first.station.name, 'Early');
      expect(stops.last.station.name, 'Late');
    });

    test('a station without a pump price is still shown', () {
      final stops = fuelStopsNearRoute(
        path: highway,
        stations: [station('NoPrice', 17.6000, 120.3920, price: null)],
      );
      expect(stops, hasLength(1));
      expect(stops.single.station.fuelPricePhp, isNull);
    });

    test('a degenerate path finds nothing', () {
      expect(
        fuelStopsNearRoute(path: highway.take(1).toList(), stations: []),
        isEmpty,
      );
    });
  });
}
