import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/itinerary_models.dart';
import 'package:oneventure/data/planner_models.dart';
import 'package:oneventure/data/planner_service.dart';
import 'package:oneventure/features/planner/budget_screen.dart';

import 'fake_backend.dart';

/// The budget screen shows where the fuel price came from and keeps the copy
/// focused on features instead of internal plan metadata.
///
/// The fuel line names the station on the planned drive whose pump price was
/// used, with the corridor range it was compared against. Model names, plan
/// methods, and fallback details never appear in the UI.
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

  testWidgets('budget shows the route fuel price without plan metadata',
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
    expect(store.hasPlan, isTrue);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BudgetScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The fuel line itself names the station that set the price.
    expect(
      find.textContaining('at ₱62.50/L · Shell Bantay'),
      findsOneWidget,
    );

    // The price source card, with the corridor comparison.
    await _scrollUntil(tester, find.text('Where the fuel price came from'));
    expect(find.text('Shell Bantay'), findsOneWidget);
    expect(find.text('Route station'), findsOneWidget);
    expect(
      find.textContaining('Compared 3 stations along the drive'),
      findsOneWidget,
    );
    expect(find.textContaining('62.10'), findsOneWidget);
    expect(find.textContaining('62.80'), findsOneWidget);
    expect(find.textContaining('district-wide price is'), findsOneWidget);

    // Internal plan metadata stays out of the UI.
    await _scrollUntil(tester, find.text('View the itinerary'));
    expect(find.textContaining('decision-tree'), findsNothing);
    expect(find.textContaining('fuel model'), findsNothing);
    expect(find.textContaining('model dt-2026.1'), findsNothing);
    expect(find.text('decision_tree'), findsNothing);
  });

  testWidgets(
      'budget labels a district-priced plan when no station is on the route',
      (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final vehicle = app.vehicles.first;
    final store = PlannerStore(
      service: _DistrictPlanService(),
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
      const MaterialApp(home: Scaffold(body: BudgetScreen())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The fuel warning and price stay user-facing; internal method labels do not.
    await _scrollUntil(tester, find.text('Before you go'));
    expect(find.textContaining('Fuel use is estimated'), findsOneWidget);
    expect(find.textContaining('formula fallback'), findsNothing);
    expect(find.textContaining('Decision Tree'), findsNothing);

    await _scrollUntil(tester, find.text('District price'));
    expect(find.textContaining('No priced station sits on this drive'),
        findsOneWidget);

    await _scrollUntil(tester, find.text('View the itinerary'));
    expect(find.textContaining('fuel-model'), findsNothing);
    expect(find.textContaining('Decision Tree'), findsNothing);
  });
}

/// Drags the planner scrollable until [finder] is built, or gives up.
///
/// The budget screen is a long list; widgets below the fold do not exist
/// until the list builds them.
Future<void> _scrollUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 30 && finder.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A fixed plan priced at a station on the route, generated by the tree.
class _PlanService extends PlannerService {
  @override
  Future<ItineraryPlan> recommend(
    TripPreferences prefs,
    int vehicleId, {
    List<int>? destinationIds,
  }) async {
    return ItineraryPlan.fromJson(_planJson(fuelPrice: _routeStationPrice()));
  }

  @override
  Future<List<ItineraryCandidate>> candidates(
    TripPreferences prefs,
    int vehicleId,
  ) async {
    return const [];
  }

  @override
  Future<Map<String, dynamic>> defaults() async => const {};
}

/// The same plan when no priced station sits on the drive: the district-wide
/// table is used and the plan method says the tree was unavailable.
class _DistrictPlanService extends _PlanService {
  @override
  Future<ItineraryPlan> recommend(
    TripPreferences prefs,
    int vehicleId, {
    List<int>? destinationIds,
  }) async {
    return ItineraryPlan.fromJson(
      _planJson(
        fuelPrice: const {
          'price_per_liter': 62.5,
          'source': 'district-price',
          'used_station': false,
          'station': null,
          'district_price_php': 62.5,
          'stations_considered': 0,
          'corridor_min_php': null,
          'corridor_max_php': null,
          'corridor_average_php': null,
        },
        planMethod: 'fuel-model plan search (Decision Tree unavailable)',
        warnings: const [
          'Fuel uses the labelled formula fallback because the Decision Tree '
              'model is not available.',
        ],
      ),
    );
  }
}

Map<String, dynamic> _routeStationPrice() => {
      'price_per_liter': 62.5,
      'source': 'route-station',
      'used_station': true,
      'station': {
        'destination_id': 12,
        'name': 'Shell Bantay',
        'town': 'Bantay',
        'latitude': 17.5848,
        'longitude': 120.3918,
        'fuel_type': 'gasoline',
        'price_per_liter': 62.5,
        'detour_km': 0.31,
      },
      'district_price_php': 62.5,
      'stations_considered': 3,
      'corridor_min_php': 62.1,
      'corridor_max_php': 62.8,
      'corridor_average_php': 62.47,
    };

Map<String, dynamic> _planJson({
  required Map<String, dynamic> fuelPrice,
  String planMethod = 'decision-tree plan search',
  List<String> warnings = const [],
}) =>
    {
      'stops': [
        {
          'destination_id': 7,
          'name': 'Calle Crisologo',
          'category': 'Historical Landmark',
          'town': 'Vigan City',
          'description': 'Cobblestone street',
          'latitude': 17.5721,
          'longitude': 120.3889,
          'stop_order': 1,
          'day': 1,
          'estimated_visit_minutes': 45,
          'entrance_fee_php': 0,
          'avg_meal_cost_php': 0,
          'score': 0.9,
        },
      ],
      'days': [
        {
          'day': 1,
          'stops': [],
          'legs': [],
          'distance_km': 5,
          'visit_minutes': 45,
          'returns_home': true,
          'overnight_town': null,
          'overnight_cost_php': 0,
        },
      ],
      'legs': [
        {'from': 'Vigan City Plaza', 'to': 'Calle Crisologo', 'km': 2.5, 'minutes': 6},
        {'from': 'Calle Crisologo', 'to': 'Vigan City Plaza', 'km': 2.5, 'minutes': 6},
      ],
      'start': {
        'latitude': 17.5747,
        'longitude': 120.3869,
        'name': 'Vigan City Plaza',
      },
      'distance_km': 5,
      'travel_time_min': 12,
      'predicted_fuel_l': 0.5,
      'fuel_cost_php': 31.25,
      'entrance_cost_php': 0,
      'meal_cost_php': 500,
      'lodging_cost_php': 0,
      'total_cost_php': 531.25,
      'budget_php': 12000,
      'remaining_budget_php': 11468.75,
      'vehicle_id': 3,
      'price_per_liter': 62.5,
      'fuel_price': fuelPrice,
      'plan_method': planMethod,
      'plan_options_evaluated': 2,
      'plan_selected_reason':
          'Priced 2 route options with the fuel model and chose the '
          'content-first plan with the best content value per peso of '
          'predicted fuel.',
      'method': 'decision_tree',
      'model_version': 'dt-2026.1',
      'fallback_reason': null,
      'warnings': warnings,
      'request': {'travelers': 2, 'days': 1},
    };
