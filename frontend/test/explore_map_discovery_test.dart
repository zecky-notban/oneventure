import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/map/oneventure_map.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/oneventure_api.dart';
import 'package:oneventure/features/explore/explore_map.dart';

import 'fake_backend.dart';

/// ExploreMap's discovery layer: approved POIs for the visible area are
/// fetched from `GET /osm/pois`, registered in the store, and rendered as a
/// selectable card with a Details action.
void main() {
  setUp(() {
    AuthService.instance.signOut();
    ApiClient.debugInstance = ApiClient.forTest(
      httpClient: FakeOneVentureBackend(),
    );
    OneVentureMap.debugSurfaceBuilder = (context) => const ColoredBox(
          color: Color(0xFFFDF1F5),
          child: Center(child: Text('map')),
        );
  });

  tearDown(() {
    OneVentureMap.debugSurfaceBuilder = null;
  });

  Future<void> pumpMap(
    WidgetTester tester, {
    required String? selectedId,
    required ValueChanged<String?> onSelect,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreMap(
            spots: const [],
            selectedId: selectedId,
            onSelect: onSelect,
            discover: true,
            api: OneVentureApi(baseUrl: 'http://fake.invalid'),
          ),
        ),
      ),
    );
    // Post-frame fetch + fake-backend response + store notification.
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
  }

  testWidgets('discovered POIs register in the store for detail and trips',
      (tester) async {
    final before = AppStore.instance.destinations.length;
    await pumpMap(tester, selectedId: null, onSelect: (_) {});

    expect(AppStore.instance.destinations.length, greaterThan(before));
    expect(
      AppStore.instance.destinationById('destination-1'),
      isNotNull,
    );
  });

  testWidgets('a selected POI shows a card with details', (tester) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreMap(
            spots: const [],
            selectedId: 'destination-1',
            onSelect: (id) => selected = id,
            discover: true,
            onOpenDetails: (_) {},
            api: OneVentureApi(baseUrl: 'http://fake.invalid'),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));

    // The card names the approved place and offers its details; Explore is
    // browsing only — no trip actions live here.
    expect(find.text('Add to trip'), findsNothing);
    expect(find.text('Details'), findsOneWidget);
    expect(
      find.byTooltip('Close'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Close'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(selected, isNull);
  });

  testWidgets('discovery stays off for the detail-screen locator map',
      (tester) async {
    final before = AppStore.instance.destinations.length;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 220,
            child: ExploreMap(
              spots: const [],
              selectedId: null,
              onSelect: (_) {},
              // discover defaults to false.
              api: OneVentureApi(baseUrl: 'http://fake.invalid'),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));

    expect(AppStore.instance.destinations.length, before);
  });
}
