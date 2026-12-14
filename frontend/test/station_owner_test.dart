import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/app_nav.dart';
import 'package:oneventure/core/map/oneventure_map.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/models.dart';
import 'package:oneventure/data/station_service.dart';
import 'package:oneventure/main.dart';

import 'fake_backend.dart';

void main() {
  // The native map cannot be built under the test binding (no platform
  // channel), so the form test stubs it like widget_test.dart does.
  setUp(() {
    OneVentureMap.debugSurfaceBuilder = (context) => const SizedBox.expand();
    AppNav.instance.go(0);
    AuthService.instance.signOut();
    ApiClient.debugInstance = ApiClient.forTest(
      httpClient: FakeOneVentureBackend(),
    );
    StationStore.instance.resetForTest();
  });

  tearDown(() => OneVentureMap.debugSurfaceBuilder = null);

  /// The Admin makes the LGU account, then the LGU signs in with the returned
  /// temporary password.
  Future<void> signInLgu(String email, String municipality) async {
    final auth = AuthService.instance;
    auth.signOut();
    await auth.signIn(
      email: AuthService.demoAdminEmail,
      password: AuthService.demoAdminPassword,
      delay: Duration.zero,
    );
    final made = await ApiClient.instance.createLguAdmin(
      name: 'Vigan City LGU',
      email: email,
      municipality: municipality,
    );
    auth.signOut();
    await auth.signIn(
      email: email,
      password: made['temporary_password'] as String,
      delay: Duration.zero,
    );
  }

  /// Pins the location through the map picker. The harness's mocked geolocator
  /// answers with a fixed Vigan fix, so "My location" is deterministic.
  Future<void> pinLocationOnMap(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('location-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('location-use-current')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('location-confirm')));
    await tester.pumpAndSettle();
  }

  tearDown(() {
    StationStore.instance.resetForTest();
  });

  test('Destination parses per-product station prices', () {
    final station = Destination.fromJson({
      'id': 'destination-9',
      'destination_id': 9,
      'name': 'Parsed Fuel',
      'category': 'Gas Station',
      'latitude': 17.57,
      'longitude': 120.38,
      'fuel_price_php': 61.50,
      'owner_user_id': 42,
      'station_prices': {
        'gasoline': 61.5,
        'diesel': 58.0,
        'kerosene': 70.0,
      },
    });

    expect(station.isGasStation, isTrue);
    expect(station.ownerUserId, 42);
    expect(station.priceForFuelType(FuelType.gasoline), 61.5);
    expect(station.priceForFuelType(FuelType.diesel), 58.0);
    expect(station.lowestStationPrice, 58.0);

    // A station with only the legacy single price still answers, but has no
    // diesel-specific figure to pretend about.
    final legacy = Destination.fromJson({
      'id': 'destination-10',
      'destination_id': 10,
      'name': 'Legacy Fuel',
      'category': 'Gas Station',
      'latitude': 17.57,
      'longitude': 120.38,
      'fuel_price_php': 60.0,
    });
    expect(legacy.priceForFuelType(FuelType.gasoline), 60.0);
    expect(legacy.priceForFuelType(FuelType.diesel), 60.0);

    // When products are listed but diesel is absent, diesel stays unknown
    // instead of showing gasoline's price.
    final noDiesel = station.copyWith(
      stationPrices: const {'gasoline': 61.5},
    );
    expect(noDiesel.priceForFuelType(FuelType.diesel), isNull);
  });

  test('UserRole maps the backend LGU Admin role', () {
    expect(UserRole.fromServer('LGU Admin'), UserRole.lguAdmin);
    expect(UserRole.lguAdmin.label, 'LGU Admin');
    expect(UserRole.fromServer('Admin'), UserRole.admin);
    expect(UserRole.fromServer('something else'), UserRole.traveler);
  });

  test('an Admin-made LGU account is scoped to its own stations', () async {
    final auth = AuthService.instance;
    await signInLgu('owner@test.ph', 'Vigan City');
    expect(auth.isLguAdmin, isTrue);
    expect(auth.municipality, 'Vigan City');
    expect(auth.isAdmin, isFalse);

    final store = StationStore.instance;
    await store.load();
    expect(store.stations, isEmpty);

    final station = await store.create({
      'name': 'Scope Fuel',
      'latitude': 17.57,
      'longitude': 120.38,
      'town': 'Vigan City',
    });
    await store.setPrices(station.serverId!, const {
      StationFuelTypes.gasoline: 61.25,
      StationFuelTypes.diesel: 57.75,
    });

    final reloaded = StationStore.instance;
    await reloaded.load();
    expect(reloaded.stations, hasLength(1));
    expect(reloaded.stations.single.stationPrices['diesel'], 57.75);

    // A traveler account cannot reach the same surface.
    auth.signOut();
    await auth.signIn(
      email: AuthService.demoEmail,
      password: AuthService.demoPassword,
      delay: Duration.zero,
    );
    await expectLater(
      ApiClient.instance.getMyStations(),
      throwsA(isA<ApiException>()),
    );
  });

  testWidgets('LGU Admin adds a station and publishes fuel prices', (
    tester,
  ) async {
    // Tall viewport so the whole station form (details + four prices + save)
    // is laid out without scrolling in the test.
    tester.view.physicalSize = const Size(1170, 4200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await signInLgu('owner-ui@test.ph', 'Vigan City');
    await tester.pumpWidget(const OneVentureApp());

    for (var i = 0; i < 60 && find.text('My stations').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    for (var i = 0; i < 60 && find.text('No stations yet').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(find.text('LGU'), findsOneWidget);
    expect(find.text('My stations'), findsOneWidget);
    expect(find.text('No stations yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('station-add-first')));
    await tester.pumpAndSettle();

    // A new station has no pin: saving is blocked until one is dropped.
    await tester.tap(find.byKey(const Key('station-save')));
    await tester.pumpAndSettle();
    expect(find.text('Pin the location on the map.'), findsOneWidget);

    await pinLocationOnMap(tester);
    await tester.enterText(
      find.byKey(const Key('station-name')),
      'Test Fuel Hub',
    );
    await tester.enterText(
      find.byKey(const Key('station-town')),
      'Vigan City',
    );
    await tester.enterText(
      find.byKey(const Key('station-price-gasoline')),
      '61.50',
    );
    await tester.enterText(
      find.byKey(const Key('station-price-diesel')),
      '58.25',
    );
    await tester.tap(find.byKey(const Key('station-save')));
    await tester.pumpAndSettle();

    expect(find.text('Test Fuel Hub'), findsOneWidget);
    expect(find.textContaining('Gasoline (Regular) · ₱61.50'), findsOneWidget);
    expect(find.textContaining('Diesel · ₱58.25'), findsOneWidget);

    // The station is on the signed-in owner's backend list, prices included.
    final mine = await ApiClient.instance.getMyStations();
    expect(mine, hasLength(1));
    final row = mine.single as Map<String, dynamic>;
    expect(row['name'], 'Test Fuel Hub');
    expect(row['owner_user_id'], isNotNull);
    expect(
      (row['station_prices'] as Map)['gasoline'],
      closeTo(61.50, 1e-9),
    );
  });
}
