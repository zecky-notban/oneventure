import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/itinerary_models.dart';
import 'package:oneventure/data/planner_models.dart';
import 'package:oneventure/data/planner_service.dart';

import 'fake_backend.dart';

/// Frontend transport and store tests for the backend auto-itinerary flow.
///
/// These prove the app only forwards structured inputs and renders what the
/// server returns; no ranking, routing, fuel, or budget math happens here.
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
    AuthService.instance.signOut();
  });

  group('itinerary transport models', () {
    test('ItineraryCandidate.fromJson reads the ranked picker row', () {
      final candidate = ItineraryCandidate.fromJson({
        'destination_id': 7,
        'name': 'Calle Crisologo',
        'category': 'Historical Landmark',
        'town': 'Vigan City',
        'description': 'Cobblestone street',
        'latitude': 17.5721,
        'longitude': 120.3889,
        'rating': 4.8,
        'estimated_visit_minutes': 45,
        'entrance_fee_php': 50,
        'avg_meal_cost_php': 250,
        'distance_km': 12.5,
        'entrance_total_php': 100,
        'meal_total_php': 500,
        'fuel_cost_php': 95.5,
        'estimated_trip_cost_php': 695.5,
        'score': 0.9123,
        'reason': 'Matches historical and is close',
      });

      expect(candidate.destinationId, 7);
      expect(candidate.name, 'Calle Crisologo');
      expect(candidate.visitMinutes, 45);
      expect(candidate.entranceFee, 50);
      expect(candidate.mealCost, 250);
      expect(candidate.distanceKm, 12.5);
      expect(candidate.entranceTotal, 100);
      expect(candidate.mealTotal, 500);
      expect(candidate.fuelCost, 95.5);
      expect(candidate.estimatedTripCost, 695.5);
      expect(candidate.score, closeTo(0.9123, 1e-9));
      expect(candidate.reason, 'Matches historical and is close');
    });

    test('ItineraryPlan.fromJson maps nested days, legs, and request', () {
      final plan = ItineraryPlan.fromJson(_planJson());

      expect(plan.stops, hasLength(1));
      expect(plan.stops.single.destinationId, 7);
      expect(plan.stops.single.stopOrder, 1);
      expect(plan.days, hasLength(1));
      expect(plan.days.single.day, 1);
      expect(plan.days.single.returnsHome, isTrue);
      expect(plan.days.single.stops.single.name, 'Calle Crisologo');
      expect(plan.days.single.legs.single.from, 'Vigan City Plaza');
      expect(plan.legs.single.km, 2.5);
      expect(plan.startName, 'Vigan City Plaza');
      expect(plan.startLat, 17.5747);
      expect(plan.startLon, 120.3869);
      expect(plan.distanceKm, 5);
      expect(plan.travelTimeMin, 12);
      expect(plan.fuelLitres, 0.5);
      expect(plan.fuelCost, 31.25);
      expect(plan.mealCost, 500);
      expect(plan.lodgingCost, 1200);
      expect(plan.totalCost, 1731.25);
      expect(plan.budget, 12000);
      expect(plan.remainingBudget, 10268.75);
      expect(plan.travelers, 2);
      expect(plan.vehicleId, 3);
      expect(plan.pricePerLitre, 62.5);
      expect(plan.method, 'decision_tree');
      expect(plan.modelVersion, 'dt-2026.1');
      expect(plan.usedFallback, isFalse);
      expect(plan.warnings, ['Fuel uses the formula fallback']);
    });

    test('ItineraryPlan.fromJson reads the fuel price source and plan method',
        () {
      final plan = ItineraryPlan.fromJson(_planJson());

      expect(plan.fuelPrice, isNotNull);
      expect(plan.fuelPrice!.source, 'route-station');
      expect(plan.fuelPrice!.usedStation, isTrue);
      expect(plan.fuelPrice!.stationName, 'Shell Bantay');
      expect(plan.fuelPrice!.stationTown, 'Bantay');
      expect(plan.fuelPrice!.stationDetourKm, closeTo(0.31, 1e-9));
      expect(plan.fuelPrice!.districtPrice, 62.5);
      expect(plan.fuelPrice!.stationsConsidered, 3);
      expect(plan.fuelPrice!.corridorMin, closeTo(62.1, 1e-9));
      expect(plan.fuelPrice!.corridorMax, closeTo(62.8, 1e-9));
      expect(plan.fuelPrice!.corridorAverage, closeTo(62.47, 1e-9));
      expect(plan.pricedAtRouteStation, isTrue);
      expect(plan.builtWithDecisionTree, isTrue);
      expect(plan.planMethod, 'decision-tree plan search');
      expect(plan.planOptionsEvaluated, 2);
      expect(plan.planSelectedReason, contains('fuel model'));

      // A district-price response parses just as plainly.
      final districtPlan = ItineraryPlan.fromJson({
        ..._planJson(),
        'price_per_liter': 62.5,
        'fuel_price': {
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
        'plan_method': 'fuel-model plan search (Decision Tree unavailable)',
        'plan_options_evaluated': 1,
        'plan_selected_reason': '',
      });
      expect(districtPlan.pricedAtRouteStation, isFalse);
      expect(districtPlan.builtWithDecisionTree, isFalse);
      expect(districtPlan.fuelPrice!.stationName, isNull);
    });

    test('BudgetBreakdown projects the backend plan without recomputing', () {
      final plan = ItineraryPlan.fromJson(_planJson());
      final budget = BudgetBreakdown.fromPlan(
        plan,
        budget: 12000,
        travelers: 2,
        days: 2,
      );

      expect(budget.fuel, plan.fuelCost);
      expect(budget.food, plan.mealCost);
      expect(budget.accommodation, plan.lodgingCost);
      expect(budget.entrance, plan.entranceCost);
      expect(budget.total, plan.totalCost);
      expect(budget.remaining, 12000 - plan.totalCost);
      expect(budget.overBudget, isFalse);
      expect(budget.perTraveler, plan.totalCost / 2);
      expect(budget.perDay, plan.totalCost / 2);
      expect(
        budget.lines.map((line) => line.label),
        containsAll(<String>['Fuel', 'Meals', 'Lodging']),
      );
      // The fuel line says where its per-litre price came from.
      final fuelNote = budget.lines
          .firstWhere((line) => line.label == 'Fuel')
          .note!;
      expect(fuelNote, contains('Shell Bantay'));
      expect(fuelNote, contains('62.50'));
    });
  });

  group('PlannerStore', () {
    test('load stores the backend candidates and clears the error', () async {
      final service = _FakePlannerService();
      final store = PlannerStore(
        service: service,
        initial: _prefs(),
      );

      await store.load();

      expect(store.loading, isFalse);
      expect(store.error, isNull);
      expect(store.recommendations, hasLength(2));
      expect(store.recommendations.first.name, 'Calle Crisologo');
      expect(service.lastVehicleId, store.vehicleServerId);
    });

    test('toggleDestination resolves backend ids and destination slugs', () {
      final service = _FakePlannerService();
      final store = PlannerStore(service: service, initial: _prefs());
      final destination = app.destinations.first;

      store.toggleDestination(destination.serverId!);
      expect(store.selectedCount, 1);
      expect(store.isSelected(destination.id), isTrue);
      expect(store.selectedAttractions.single.id, destination.id);

      store.toggleDestination(destination.id);
      expect(store.selectedCount, 0);
      expect(store.isSelected(destination.serverId!), isFalse);
    });

    test('generate sends manual picks and never silently trims them', () async {
      final service = _FakePlannerService();
      final store = PlannerStore(service: service, initial: _prefs());
      final first = app.destinations.first;
      final second = app.destinations[1];

      store.toggleDestination(first.serverId!);
      store.toggleDestination(second.serverId!);
      await store.generate();

      expect(service.lastDestinationIds, [
        first.serverId,
        second.serverId,
      ]);
      expect(store.hasPlan, isTrue);
      expect(store.itinerary!.stops.single.name, 'Calle Crisologo');
      expect(store.budget.total, store.itinerary!.totalCost);
    });

    test('generate(auto: true) lets the backend choose destinations', () async {
      final service = _FakePlannerService();
      final store = PlannerStore(service: service, initial: _prefs());

      await store.generate(auto: true);

      expect(service.lastDestinationIds, isNull);
      expect(store.hasPlan, isTrue);
    });

    test('generate without a selection fails with a clear message', () async {
      final service = _FakePlannerService();
      final store = PlannerStore(service: service, initial: _prefs());

      await store.generate();

      expect(service.recommendCalls, 0);
      expect(store.hasPlan, isFalse);
      expect(store.error, contains('Select at least one destination'));
    });

    test('a service failure surfaces the message and clears the plan',
        () async {
      final service = _FakePlannerService(failRecommend: true);
      final store = PlannerStore(service: service, initial: _prefs());
      store.toggleDestination(app.destinations.first.serverId!);

      await store.generate();

      expect(store.hasPlan, isFalse);
      expect(store.error, 'The itinerary could not be built. Try again.');
      expect(store.budget.isEmpty, isTrue);
    });

    test('savePlan persists the trip on the backend and resolves its id',
        () async {
      final service = _FakePlannerService();
      final store = PlannerStore(service: service, initial: _prefs());
      store.toggleDestination(app.destinations.first.serverId!);
      await store.generate();
      expect(store.hasPlan, isTrue);

      final saved = await store.savePlan();
      expect(saved, isNotNull);
      // The trip reached the backend and the re-synced row (with the
      // snapshot fields the server computed) lives in the store.
      final savedId = saved!.id;
      final synced = app.tripById(savedId)!;
      // The plan's stop (destination_id 7) resolved against the catalog.
      expect(synced.stops.map((stop) => stop.destination.id), ['destination-7']);
      expect(app.trips.any((trip) => trip.id == savedId), isTrue);
    });
  });
}

TripPreferences _prefs() {
  final vehicle = AppStore.instance.vehicles.first;
  return TripPreferences(
    startName: 'Vigan City Plaza',
    startLat: 17.5747,
    startLon: 120.3869,
    travelers: 2,
    days: 2,
    budget: 12000,
    budgetMin: 8000,
    interests: const {'historical'},
    vehicleId: vehicle.id,
    startDate: DateTime(2026, 1, 1),
  );
}

Map<String, dynamic> _planJson() => {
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
          'legs': [
            {
              'from': 'Vigan City Plaza',
              'to': 'Calle Crisologo',
              'km': 2.5,
              'minutes': 6,
            },
          ],
          'distance_km': 5,
          'visit_minutes': 45,
          'returns_home': true,
          'overnight_town': null,
          'overnight_cost_php': 0,
        },
      ],
      'legs': [
        {
          'from': 'Vigan City Plaza',
          'to': 'Calle Crisologo',
          'km': 2.5,
          'minutes': 6,
        },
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
      'lodging_cost_php': 1200,
      'total_cost_php': 1731.25,
      'budget_php': 12000,
      'remaining_budget_php': 10268.75,
      'vehicle_id': 3,
      'price_per_liter': 62.5,
      'fuel_price': {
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
      },
      'plan_method': 'decision-tree plan search',
      'plan_options_evaluated': 2,
      'plan_selected_reason':
          'Priced 2 route options with the fuel model and chose the '
          'content-first plan with the best content value per peso of '
          'predicted fuel.',
      'method': 'decision_tree',
      'model_version': 'dt-2026.1',
      'fallback_reason': null,
      'warnings': ['Fuel uses the formula fallback'],
      'request': {'travelers': 2, 'days': 2},
    };

class _FakePlannerService extends PlannerService {
  _FakePlannerService({this.failRecommend = false});

  final bool failRecommend;
  int recommendCalls = 0;
  int? lastVehicleId;
  List<int>? lastDestinationIds;

  @override
  Future<List<ItineraryCandidate>> candidates(
    TripPreferences prefs,
    int vehicleId,
  ) async {
    lastVehicleId = vehicleId;
    return const [
      ItineraryCandidate(
        destinationId: 7,
        name: 'Calle Crisologo',
        category: 'Historical Landmark',
        town: 'Vigan City',
        description: 'Cobblestone street',
        latitude: 17.5721,
        longitude: 120.3889,
        rating: 4.8,
        visitMinutes: 45,
        entranceFee: 0,
        mealCost: 0,
        distanceKm: 2.5,
        entranceTotal: 0,
        mealTotal: 0,
        fuelCost: 15,
        estimatedTripCost: 15,
        score: 0.9,
        reason: 'Matches historical',
      ),
      ItineraryCandidate(
        destinationId: 8,
        name: 'Bantay Bell Tower',
        category: 'Historical Landmark',
        town: 'Bantay',
        description: 'Hilltop tower',
        latitude: 17.58,
        longitude: 120.39,
        rating: 4.6,
        visitMinutes: 30,
        entranceFee: 20,
        mealCost: 0,
        distanceKm: 3.5,
        entranceTotal: 40,
        mealTotal: 0,
        fuelCost: 20,
        estimatedTripCost: 60,
        score: 0.8,
        reason: 'Nearby',
      ),
    ];
  }

  @override
  Future<ItineraryPlan> recommend(
    TripPreferences prefs,
    int vehicleId, {
    List<int>? destinationIds,
  }) async {
    recommendCalls++;
    lastVehicleId = vehicleId;
    lastDestinationIds = destinationIds;
    if (failRecommend) {
      throw ApiException('The itinerary could not be built. Try again.');
    }
    return ItineraryPlan.fromJson(_planJson());
  }

  @override
  Future<Map<String, dynamic>> defaults() async => const {
        'lodging_per_night_php': 1200,
        'meal_per_day_per_traveler_php': 250,
      };
}
