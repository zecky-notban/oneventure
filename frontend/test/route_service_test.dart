import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oneventure/data/route_service.dart';

void main() {
  const calle = (latitude: 17.5747, longitude: 120.3869);
  const bantay = (latitude: 17.61, longitude: 120.42);

  String osrmBody() => jsonEncode({
        'routes': [
          {
            'distance': 5420.0,
            'duration': 480.0,
            'geometry': {
              'coordinates': [
                [120.3869, 17.5747],
                [120.40, 17.59],
                [120.42, 17.61],
              ],
            },
          },
        ],
      });

  test('reads OSRM geometry as latitude/longitude points', () async {
    late Uri requested;
    final service = RouteService(
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(osrmBody(), 200);
      }),
    );

    final path = await service.route([calle, bantay]);

    expect(path, isNotNull);
    expect(path!.points, hasLength(3));
    expect(path.points.first.latitude, 17.5747);
    expect(path.points.first.longitude, 120.3869);
    expect(path.points.last.latitude, 17.61);
    expect(path.points.last.longitude, 120.42);
    expect(path.distanceKm, closeTo(5.42, 1e-9));
    expect(path.durationMin, 8);

    // Requests are lon,lat and ask for the full GeoJSON geometry.
    expect(requested.path, contains('120.3869,17.5747;120.42,17.61'));
    expect(requested.query, contains('geometries=geojson'));
    expect(requested.query, contains('overview=full'));
  });

  test('a failed or malformed answer falls back to no route', () async {
    final failing = RouteService(
      client: MockClient((_) async => http.Response('', 500)),
    );
    expect(await failing.route([calle, bantay]), isNull);

    final empty = RouteService(
      client: MockClient((_) async => http.Response('{"routes": []}', 200)),
    );
    expect(await empty.route([calle, bantay]), isNull);

    final wrongShape = RouteService(
      client: MockClient((_) async => http.Response('{"routes": [{}]}', 200)),
    );
    expect(await wrongShape.route([calle, bantay]), isNull);

    final unreachable = RouteService(
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    expect(await unreachable.route([calle, bantay]), isNull);
  });

  test('an off-road origin is snapped to the nearest road', () async {
    // The device sits off the road network (a house, a field), so OSRM answers
    // NoRoute for that exact coordinate and the line used to go straight.
    const offRoad = (latitude: 17.5747, longitude: 120.3869);
    final requested = <String>[];
    final service = RouteService(
      client: MockClient((request) async {
        final path = request.url.path;
        requested.add(path);
        if (path.contains('/nearest/')) {
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'waypoints': [
                {
                  'location': [120.3875, 17.5750],
                  'distance': 68.4,
                },
              ],
            }),
            200,
          );
        }
        if (path.contains('120.3869,17.5747;')) {
          return http.Response(
            jsonEncode({'code': 'NoRoute', 'routes': <dynamic>[]}),
            200,
          );
        }
        return http.Response(osrmBody(), 200);
      }),
    );

    final path = await service.route([offRoad, bantay]);

    expect(path, isNotNull);
    expect(path!.distanceKm, closeTo(5.42, 1e-9));
    // The nearest road was asked for, then the route was retried from it.
    expect(requested.any((p) => p.contains('/nearest/v1/driving/')), isTrue);
    expect(requested.last, contains('120.3875,17.575;120.42,17.61'));
    // The snapped answer is reused instead of re-asking for the same point.
    await service.nearestRoad(offRoad);
    expect(requested.where((p) => p.contains('/nearest/')), hasLength(1));
  });

  test('no road nearby returns no route', () async {
    var calls = 0;
    final service = RouteService(
      client: MockClient((_) async {
        calls++;
        return http.Response(
          jsonEncode({'code': 'NoSegment', 'routes': <dynamic>[]}),
          200,
        );
      }),
    );

    expect(await service.route([calle, bantay]), isNull);
    // Bounded: one route attempt, two nearest lookups, one last route attempt.
    expect(calls, lessThanOrEqualTo(6));
  });

  test('a single point needs no route', () async {
    var calls = 0;
    final service = RouteService(
      client: MockClient((_) async {
        calls++;
        return http.Response(osrmBody(), 200);
      }),
    );

    expect(await service.route([calle]), isNull);
    expect(calls, 0);
  });

  test('a resolved route is reused for the same waypoints', () async {
    var calls = 0;
    final service = RouteService(
      client: MockClient((_) async {
        calls++;
        return http.Response(osrmBody(), 200);
      }),
    );

    await service.route([calle, bantay]);
    await service.route([calle, bantay]);
    expect(calls, 1);

    // A different waypoint set is a different route.
    await service.route([calle, (latitude: 17.63, longitude: 120.44)]);
    expect(calls, 2);
  });
}
