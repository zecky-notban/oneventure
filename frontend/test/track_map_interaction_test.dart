import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dart:convert';

import 'package:oneventure/core/map/oneventure_map.dart';
import 'package:oneventure/data/gps_service.dart';
import 'package:oneventure/data/models.dart';
import 'package:oneventure/data/route_service.dart';
import 'package:oneventure/data/oneventure_api.dart';
import 'package:oneventure/core/utils/route_following.dart';
import 'package:oneventure/features/track/route_map_card.dart';

/// The Track screen's map has to stay pannable.
///
/// Track embeds the map in a vertical `ListView`, and that combination is where
/// a map silently stops responding: wrapping a platform view in a `ClipRRect`
/// can stop touches reaching the view at all, and the ancestor ListView's
/// vertical drag competes with the map's own pan in the gesture arena.
///
/// These use [OneVentureMap.debugSurfaceBuilder] — the native map cannot be built
/// in a widget test — so they assert on the surrounding widget structure, which
/// is where the clipping regression would show up.
void main() {
  late OneVentureApi api;

  setUp(() {
    OneVentureMap.debugSurfaceBuilder = (context) =>
        const ColoredBox(color: Color(0xFFFDF1F5));
    api = OneVentureApi(
      baseUrl: 'http://unit.test',
      client: MockClient((_) async => http.Response('[]', 200)),
    );
  });

  tearDown(() => OneVentureMap.debugSurfaceBuilder = null);

  Future<void> pumpCard(
    WidgetTester tester, {
    GpsFix? gpsFix,
    List<Destination> stops = const [],
    ({double latitude, double longitude})? origin,
    bool fallbackToStraight = false,
    List<RouteFuelStop> fuelStops = const [],
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RouteMapCard(
              api: api,
              gpsFix: gpsFix,
              stops: stops,
              origin: origin,
              fallbackToStraight: fallbackToStraight,
              fuelStops: fuelStops,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Destination stop(String id, String name, double latitude, double longitude) =>
      Destination(
        id: id,
        name: name,
        category: 'attraction',
        town: 'Vigan',
        latitude: latitude,
        longitude: longitude,
      );

  const gps = GpsFix(
    latitude: 17.5747,
    longitude: 120.3869,
    speedMps: 0,
    accuracyM: 5,
  );

  testWidgets('the Track map is not trapped inside a rounded clip', (
    tester,
  ) async {
    await pumpCard(tester);

    // A ClipRRect between the card and the map surface is what cut touches off
    // from the platform view: the card looked correct but would not pan.
    expect(
      find.byType(ClipRRect),
      findsNothing,
      reason: 'the Track map card must not clip its platform view',
    );
  });

  testWidgets('no road path draws no line at all', (tester) async {
    // The route engine cannot answer (offline, off-road with no nearest road),
    // so the card must show no line rather than a straight chord that claims a
    // road the vehicle cannot drive.
    RouteService.debugInstance = RouteService(
      client: MockClient((_) async => http.Response('', 404)),
    );
    await pumpCard(
      tester,
      gpsFix: gps,
      stops: [
        stop('destination-1', 'Calle Crisologo', 17.5754, 120.3875),
        stop('destination-2', 'Bantay Bell Tower', 17.61, 120.42),
      ],
    );

    final map = tester.widget<OneVentureMap>(find.byType(OneVentureMap));
    expect(map.lines, isEmpty);
  });

  testWidgets('the line follows the first stop only', (tester) async {
    RouteService.debugInstance = RouteService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'routes': [
              {
                'distance': 400.0,
                'duration': 60.0,
                'geometry': {
                  'coordinates': [
                    [120.3869, 17.5747],
                    [120.3870, 17.5752],
                    [120.3875, 17.5754],
                  ],
                },
              },
            ],
          }),
          200,
        ),
      ),
    );
    await pumpCard(
      tester,
      gpsFix: gps,
      stops: [
        stop('destination-1', 'Calle Crisologo', 17.5754, 120.3875),
        stop('destination-2', 'Bantay Bell Tower', 17.61, 120.42),
      ],
    );

    final map = tester.widget<OneVentureMap>(find.byType(OneVentureMap));
    final line = map.lines.single;
    expect(line.points.first.latitude, closeTo(gps.latitude, 1e-9));
    expect(line.points.first.longitude, closeTo(gps.longitude, 1e-9));
    // The leg ends on the first stop; the second is not routed to yet.
    expect(line.points.last.latitude, closeTo(17.5754, 1e-6));
    expect(line.points.last.longitude, closeTo(120.3875, 1e-6));
  });

  testWidgets('fuel stops near the route draw as markers, not popups', (
    tester,
  ) async {
    RouteService.debugInstance = RouteService(
      client: MockClient((_) async => http.Response('', 404)),
    );
    const station = Destination(
      id: 'shell-bantay',
      name: 'Shell Bantay',
      category: 'Gas Station',
      town: 'Bantay',
      latitude: 17.5848,
      longitude: 120.3918,
      fuelPricePhp: 62.30,
    );
    await pumpCard(
      tester,
      gpsFix: gps,
      stops: [stop('destination-1', 'Bantay Bell Tower', 17.5891, 120.3897)],
      origin: (
        latitude: 17.5747,
        longitude: 120.3869,
      ),
      fuelStops: const [
        RouteFuelStop(station: station, alongMeters: 1200, offsetMeters: 90),
      ],
    );
    await tester.pump();

    final map = tester.widget<OneVentureMap>(find.byType(OneVentureMap));
    final fuelMarkers = map.markers
        .where((marker) => marker.id.startsWith('fuel-'))
        .toList();
    expect(fuelMarkers, hasLength(1));
    expect(fuelMarkers.single.latitude, station.latitude);
    // The label carries the pump price so the map alone can inform.
    expect(fuelMarkers.single.label, contains('62.30'));
  });

  testWidgets('without a fix the planned route through every stop is drawn', (
    tester,
  ) async {
    final requests = <Uri>[];
    RouteService.debugInstance = RouteService(
      client: MockClient((request) async {
        requests.add(request.url);
        return http.Response(
          jsonEncode({
            'routes': [
              {
                'distance': 900.0,
                'duration': 120.0,
                'geometry': {
                  'coordinates': [
                    [120.3875, 17.5754],
                    [120.40, 17.59],
                    [120.42, 17.61],
                  ],
                },
              },
            ],
          }),
          200,
        );
      }),
    );

    await pumpCard(
      tester,
      stops: [
        stop('destination-1', 'Calle Crisologo', 17.5754, 120.3875),
        stop('destination-2', 'Bantay Bell Tower', 17.61, 120.42),
      ],
    );

    final map = tester.widget<OneVentureMap>(find.byType(OneVentureMap));
    expect(map.lines, isNotEmpty);
    // The request carried both stops, so the whole plan is visible before the
    // first GPS fix arrives.
    expect(requests, isNotEmpty);
    final url = requests.first.toString();
    expect(url, contains('120.3875,17.5754'));
    expect(url, contains('120.42,17.61'));
  });

  testWidgets('straight fallback keeps a line when the router is unreachable', (
    tester,
  ) async {
    RouteService.debugInstance = RouteService(
      client: MockClient((_) async => http.Response('', 404)),
    );
    await pumpCard(
      tester,
      gpsFix: gps,
      fallbackToStraight: true,
      stops: [
        stop('destination-1', 'Calle Crisologo', 17.5754, 120.3875),
        stop('destination-2', 'Bantay Bell Tower', 17.61, 120.42),
      ],
    );

    final map = tester.widget<OneVentureMap>(find.byType(OneVentureMap));
    final line = map.lines.single;
    expect(line.points.first.latitude, closeTo(gps.latitude, 1e-9));
    expect(line.points.last.latitude, closeTo(17.5754, 1e-6));
  });

  testWidgets('the map fills a bounded, scrollable card', (tester) async {
    await pumpCard(tester);

    final card = tester.getSize(find.byType(RouteMapCard));
    expect(card.height, greaterThan(0));
    expect(card.width, greaterThan(0));
    // A zero or infinite height here is what makes a platform view fail to
    // lay out, so assert it got a real box.
    expect(card.height, lessThan(double.infinity));
  });
}
