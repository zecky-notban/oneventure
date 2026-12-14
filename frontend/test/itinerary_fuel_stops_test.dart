import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/itinerary_models.dart';
import 'package:oneventure/data/planner_models.dart';
import 'package:oneventure/data/planner_service.dart';
import 'package:oneventure/features/planner/fuel_stops_screen.dart';
import 'package:oneventure/features/planner/itinerary_screen.dart';

import 'fake_backend.dart';

/// The planner's itinerary lists every gas station that sits along the
/// planned drive, with its pump price — refuelling information, never trip
/// stops (the backend excludes the category from recommendations).
void main() {
  final app = AppStore.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ApiClient.debugInstance = ApiClient.forTest(
      httpClient: FakeOneVentureBackend(),
    );
    AuthService.instance.signOut();
    await AuthService.instance.signIn(
      email: AuthService.demoEmail,
      password: AuthService.demoPassword,
      delay: Duration.zero,
    );
    await app.syncWithServer();
  });

  tearDown(() {
    PlannerStore.debugInstance = null;
    AuthService.instance.signOut();
  });

  testWidgets('itinerary lists the gas stations along the planned route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final vehicle = app.vehicles.first;
    final store = PlannerStore(
      service: _PlanService(),
      initial: TripPreferences(
        startName: 'Vigan City Plaza',
        startLat: 17.5747,
        startLon: 120.3869,
        travelers: 2,
        days: 1,
        budget: 12000,
        vehicleId: vehicle.id,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    PlannerStore.debugInstance = store;
    await store.generate(auto: true);
    expect(store.hasPlan, isTrue);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ItineraryScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Scroll to the fuel section and expect every corridor station, in
    // driving order, with its pump price.
    var seen = false;
    for (var i = 0; i < 30 && !seen; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Fuel along the route').evaluate().isNotEmpty) {
        seen = true;
      }
    }
    expect(seen, isTrue, reason: 'the itinerary must list the fuel stops');
    expect(find.text('Shell Bantay'), findsOneWidget);
    expect(find.text('Seaoil Magsingal'), findsOneWidget);
    expect(find.textContaining('62.30'), findsOneWidget);
    expect(find.textContaining('62.10'), findsOneWidget);
  });

  testWidgets('fuel stops screen lists the route stations when a plan exists',
      (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final vehicle = app.vehicles.first;
    final store = PlannerStore(
      service: _PlanService(),
      initial: TripPreferences(
        startName: 'Vigan City Plaza',
        startLat: 17.5747,
        startLon: 120.3869,
        travelers: 2,
        days: 1,
        budget: 12000,
        vehicleId: vehicle.id,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    PlannerStore.debugInstance = store;
    await store.generate(auto: true);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FuelStopsScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Along the planned route'), findsOneWidget);
    expect(find.text('Shell Bantay'), findsOneWidget);
    expect(find.text('Seaoil Magsingal'), findsOneWidget);
    // Both seeded stations are on the corridor, so nothing is left over.
    expect(find.text('No stations in the catalog'), findsOneWidget);
  });

  testWidgets('fuel stops screen without a plan lists the catalog by price',
      (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final vehicle = app.vehicles.first;
    PlannerStore.debugInstance = PlannerStore(
      service: _PlanService(),
      initial: TripPreferences(
        startName: 'Vigan City Plaza',
        startLat: 17.5747,
        startLon: 120.3869,
        vehicleId: vehicle.id,
        startDate: DateTime(2026, 1, 1),
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FuelStopsScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('All stations'), findsOneWidget);
    // Cheapest first: Seaoil ₱62.10 before Shell ₱62.30.
    expect(find.text('Seaoil Magsingal'), findsOneWidget);
    expect(find.text('Shell Bantay'), findsOneWidget);
    final seaoilPosition = tester.getTopLeft(find.text('Seaoil Magsingal')).dy;
    final shellPosition = tester.getTopLeft(find.text('Shell Bantay')).dy;
    expect(seaoilPosition, lessThan(shellPosition));
  });
}

/// Returns the same fixed plan regardless of the request: three stops running
/// north along the highway so both seeded stations fall inside the corridor.
class _PlanService extends PlannerService {
  @override
  Future<ItineraryPlan> recommend(
    TripPreferences prefs,
    int vehicleId, {
    List<int>? destinationIds,
  }) async {
    return ItineraryPlan.fromJson(_planJson());
  }

  @override
  Future<List<ItineraryCandidate>> candidates(
    TripPreferences prefs,
    int vehicleId,
  ) async {
    return const [];
  }
}

Map<String, dynamic> _planJson() => {
      'stops': [
        _stop(1, 'Calle Crisologo', 17.5747, 120.3869),
        _stop(2, 'Bantay Bell Tower', 17.5891, 120.3897),
        _stop(3, 'Magsingal Branch Museum', 17.6280, 120.3980),
      ],
      'days': [
        {
          'day': 1,
          'stops': [],
          'legs': [],
          'distance_km': 12,
          'visit_minutes': 120,
          'returns_home': true,
        },
      ],
      'legs': [],
      'start': {
        'latitude': 17.5747,
        'longitude': 120.3869,
        'name': 'Vigan City Plaza',
      },
      'distance_km': 12,
      'travel_time_min': 24,
      'predicted_fuel_l': 1.0,
      'fuel_cost_php': 62.5,
      'entrance_cost_php': 0,
      'meal_cost_php': 500,
      'lodging_cost_php': 0,
      'total_cost_php': 562.5,
      'budget_php': 12000,
      'remaining_budget_php': 11437.5,
      'vehicle_id': 1,
      'price_per_liter': 62.5,
      'method': 'decision_tree',
      'fallback_reason': null,
      'warnings': [],
      'request': {'travelers': 2, 'days': 1},
    };

Map<String, dynamic> _stop(
  int id,
  String name,
  double latitude,
  double longitude,
) =>
    {
      'destination_id': id,
      'name': name,
      'category': 'Tourist Destination',
      'town': 'Ilocos Sur',
      'description': '',
      'latitude': latitude,
      'longitude': longitude,
      'stop_order': id,
      'day': 1,
      'estimated_visit_minutes': 60,
      'entrance_fee_php': 0,
      'avg_meal_cost_php': 0,
      'score': 0.9,
    };
