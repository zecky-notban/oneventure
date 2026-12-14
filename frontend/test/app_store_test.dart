import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:oneventure/core/utils/trip_estimator.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/gps_service.dart';
import 'package:oneventure/data/models.dart';

import 'fake_backend.dart';

/// AppStore CRUD tests. The store is online-first, so every test syncs against
/// the fake backend (same FastAPI contract) before exercising mutations.
void main() {
  final store = AppStore.instance;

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
    await store.syncWithServer();
  });

  tearDown(() {
    AuthService.instance.signOut();
  });

  test('synced data covers the thesis reference tables', () {
    // 16 curated destinations + 2 dummy gas stations for the Track strip.
    expect(store.destinations, hasLength(18));
    expect(store.restaurants, isNotEmpty);
    expect(store.vehicles.length, greaterThanOrEqualTo(304));
    expect(store.fuelPrices, hasLength(2));
    expect(
      store.fuelPrices.map((p) => p.fuelType),
      containsAll([FuelType.gasoline, FuelType.diesel]),
    );
    // A fresh account has no saved trips yet.
    expect(store.currentTrip, isNull);
  });

  test('destination search spans name, town, category, and address', () {
    expect(store.search('vigan'), isNotEmpty);
    expect(store.search('restaurant'), isNotEmpty);
    expect(store.search('calle crisologo'), isNotEmpty);
    expect(store.search('zzzz'), isEmpty);
  });

  test('destination CRUD notifies and persists locally', () {
    var notifications = 0;
    void listener() => notifications++;
    store.addListener(listener);

    const added = Destination(
      id: 'test-destination',
      name: 'Test Point',
      category: 'Tourist Destination',
      town: 'Vigan City',
      latitude: 17.57,
      longitude: 120.38,
    );
    store.addDestination(added);
    expect(store.destinationById('test-destination')?.name, 'Test Point');

    store.updateDestination(added.copyWith(name: 'Renamed Point'));
    expect(store.destinationById('test-destination')?.name, 'Renamed Point');

    store.deleteDestination('test-destination');
    expect(store.destinationById('test-destination'), isNull);
    expect(notifications, 3);

    store.removeListener(listener);
  });

  test('vehicle CRUD updates the reference table', () {
    const added = Vehicle(
      id: 'test-vehicle',
      type: 'Test Van',
      fuelType: FuelType.diesel,
      ratedKmPerLitre: 9,
      icon: Icons.directions_bus_rounded,
    );
    store.addVehicle(added);
    expect(store.vehicleById('test-vehicle')?.ratedKmPerLitre, 9);

    store.updateVehicle(added.copyWith(ratedKmPerLitre: 11));
    expect(store.vehicleById('test-vehicle')?.ratedKmPerLitre, 11);

    store.deleteVehicle('test-vehicle');
    expect(store.vehicleById('test-vehicle'), isNull);
  });

  test('updating a fuel price stamps a new update time', () {
    final before = store.fuelPriceFor(FuelType.gasoline);
    store.updateFuelPrice(FuelType.gasoline, 70.25);
    final after = store.fuelPriceFor(FuelType.gasoline);
    expect(after.pricePerLitre, 70.25);
    expect(after.updatedAt.isBefore(before.updatedAt), isFalse);

    // Restore the seeded value so other tests in this file see stable data.
    store.updateFuelPrice(FuelType.gasoline, 62.50);
  });

  test('saving a trip snapshots its estimate and can be optimized', () {
    final calle = store.destinations.firstWhere((d) => d.name == 'Calle Crisologo');
    final sinait = store.destinations.firstWhere((d) => d.name == 'Sinait Church');
    final sedan = store.vehicles.firstWhere((v) => v.vehicleType == 'sedan');
    final price = store.fuelPriceFor(sedan.fuelType);
    final estimate = TripEstimator.estimate(
      stops: [sinait, calle],
      vehicle: sedan,
      fuelPrice: price,
    );

    final trip = Trip(
      id: 'test-trip',
      name: 'Test Trip',
      stops: estimate.stops,
      vehicle: sedan,
      fuelType: sedan.fuelType,
      fuelPricePerLitre: price.pricePerLitre,
      totalDistanceKm: estimate.distanceKm,
      travelTimeMin: estimate.travelTimeMin,
      predictedFuelL: estimate.litres,
      expense: estimate.expense,
      createdAt: DateTime.now(),
    );

    store.saveTrip(trip);
    // The client id is echoed back, so local references stay stable.
    expect(store.trips.first.id, 'test-trip');
    expect(store.currentTrip?.id, 'test-trip');
    expect(store.currentTrip?.stops, hasLength(2));

    final optimized = store.optimizeTrip(trip);
    expect(optimized.stops, hasLength(2));
    expect(optimized.totalDistanceKm, greaterThan(0));

    store.deleteTrip('test-trip');
    expect(store.trips.any((t) => t.id == 'test-trip'), isFalse);
    expect(store.currentTrip?.id, isNot('test-trip'));
  });

  test('estimating from here measures the leg to the first stop', () {
    final calle = store.destinations.firstWhere((d) => d.name == 'Calle Crisologo');
    final sinait = store.destinations.firstWhere((d) => d.name == 'Sinait Church');
    final sedan = store.vehicles.firstWhere((v) => v.vehicleType == 'sedan');
    final price = store.fuelPriceFor(sedan.fuelType);
    final estimate = TripEstimator.estimate(
      stops: [calle, sinait],
      vehicle: sedan,
      fuelPrice: price,
      optimizeRoute: false,
    );

    store.saveTrip(
      Trip(
        id: 'start-trip',
        name: 'Start Trip',
        stops: estimate.stops,
        vehicle: sedan,
        fuelType: sedan.fuelType,
        fuelPricePerLitre: price.pricePerLitre,
        totalDistanceKm: estimate.distanceKm,
        travelTimeMin: estimate.travelTimeMin,
        predictedFuelL: estimate.litres,
        expense: estimate.expense,
        createdAt: DateTime.now(),
      ),
    );

    // The Traveler is a few hundred metres from the first stop, so measuring
    // from here must be longer than measuring stop-to-stop only.
    const fix = GpsFix(
      latitude: 17.5695,
      longitude: 120.3935,
      speedMps: 0,
      accuracyM: 5,
    );
    final refreshed = store.estimateTripFrom(
      'start-trip',
      AppStore.currentLocationStop(fix),
    );

    expect(refreshed, isNotNull);
    expect(refreshed!.start, isNotNull);
    expect(refreshed.totalDistanceKm, greaterThan(estimate.distanceKm));
    expect(
      refreshed.predictedFuelL,
      closeTo(refreshed.totalDistanceKm / sedan.ratedKmPerLitre, 1e-9),
    );
    expect(
      refreshed.expense,
      closeTo(refreshed.predictedFuelL * price.pricePerLitre, 1e-9),
    );
    expect(store.tripById('start-trip')?.start, isNotNull);

    store.deleteTrip('start-trip');
  });

  _addRatingTests();
}

// ---------------------------------------------------------------------------
// Ratings, trip duration, schedule edits, and history
// ---------------------------------------------------------------------------

Trip _makeTrip(String id, {int stopCount = 3}) {
  final store = AppStore.instance;
  final names = [
    'Calle Crisologo',
    'Bantay Bell Tower',
    'Magsingal Branch Museum',
    'Baluarte',
  ].take(stopCount).toList();
  final stops = names
      .map((name) => store.destinations.firstWhere((d) => d.name == name))
      .toList();
  final sedan = store.vehicles.firstWhere((v) => v.vehicleType == 'sedan');
  final price = store.fuelPriceFor(sedan.fuelType);
  final estimate = TripEstimator.estimate(
    stops: stops,
    vehicle: sedan,
    fuelPrice: price,
  );
  return Trip(
    id: id,
    name: 'Trip $id',
    stops: estimate.stops,
    vehicle: sedan,
    fuelType: sedan.fuelType,
    fuelPricePerLitre: price.pricePerLitre,
    totalDistanceKm: estimate.distanceKm,
    travelTimeMin: estimate.travelTimeMin,
    predictedFuelL: estimate.litres,
    expense: estimate.expense,
    createdAt: DateTime.now(),
  );
}

void _addRatingTests() {
  final store = AppStore.instance;

  test('ratings blend the traveler score into the community average', () {
    final destination =
        store.destinations.firstWhere((d) => d.name == 'Calle Crisologo');
    final before = store.ratingFor(destination);
    final countBefore = store.ratingCountFor(destination);

    expect(store.myRatingFor(destination.id), isNull);

    store.rateDestination(destination.id, 5);
    final updated = store.destinations.firstWhere((d) => d.id == destination.id);
    expect(store.myRatingFor(destination.id), 5);
    expect(store.ratingCountFor(updated), countBefore + 1);
    expect(store.ratingFor(updated), greaterThan(before));

    // Out-of-range input is clamped.
    store.rateDestination(destination.id, 9);
    expect(store.myRatingFor(destination.id), 5);
  });

  test('stops can be removed, and estimates follow', () {
    store.saveTrip(_makeTrip('schedule-trip'));
    final original = store
        .tripById('schedule-trip')!
        .stops
        .map((s) => s.destination.id)
        .toList();

    final toRemove = original.last;
    expect(store.removeStopFromTrip('schedule-trip', toRemove), isTrue);
    final afterRemove = store.tripById('schedule-trip')!;
    expect(afterRemove.stops, hasLength(2));
    expect(
      afterRemove.stops.map((s) => s.destination.id),
      isNot(contains(toRemove)),
    );
    // The estimate is refreshed rather than left stale.
    expect(afterRemove.totalDistanceKm, greaterThan(0));

    // A trip keeps at least one stop.
    expect(
      store.removeStopFromTrip(
        'schedule-trip',
        afterRemove.stops.first.destination.id,
      ),
      isTrue,
    );
    final single = store.tripById('schedule-trip')!;
    expect(single.stops, hasLength(1));
    expect(
      store.removeStopFromTrip(
        'schedule-trip',
        single.stops.first.destination.id,
      ),
      isFalse,
    );
    expect(store.tripById('schedule-trip')!.stops, hasLength(1));

    store.deleteTrip('schedule-trip');
  });

  test('completed and cancelled trips move to history and can be reopened',
      () {
    store.saveTrip(_makeTrip('history-trip'));
    expect(
      store.activeTrips.any((t) => t.id == 'history-trip'),
      isTrue,
    );

    store.setTripStatus('history-trip', TripStatus.cancelled);
    expect(
      store.tripById('history-trip')!.status,
      TripStatus.cancelled,
    );
    expect(
      store.activeTrips.any((t) => t.id == 'history-trip'),
      isFalse,
    );
    expect(
      store.tripHistory.any((t) => t.id == 'history-trip'),
      isTrue,
    );

    store.setTripStatus('history-trip', TripStatus.completed);
    expect(
      store.tripById('history-trip')!.status,
      TripStatus.completed,
    );
    expect(
      store.tripHistory.any((t) => t.id == 'history-trip'),
      isTrue,
    );

    store.setTripStatus('history-trip', TripStatus.planned);
    expect(
      store.activeTrips.any((t) => t.id == 'history-trip'),
      isTrue,
    );

    store.deleteTrip('history-trip');
  });
}
