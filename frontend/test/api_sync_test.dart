import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/data/auth_service.dart';
import 'package:oneventure/data/models.dart';

import 'fake_backend.dart';
import 'fake_fixtures.dart';

/// Data-layer tests against the fake backend (same FastAPI contract), proving
/// the store's server sync: login, reference-data pull, trip push with
/// server-assigned ids, and model cache round-trips.
void main() {
  setUp(() async {
    // Fresh in-memory storage per test: no session, no cached rows.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ApiClient.debugInstance = ApiClient.forTest(
      httpClient: FakeOneVentureBackend(),
    );
    AuthService.instance.signOut();
  });

  tearDown(() {
    AuthService.instance.signOut();
  });

  group('AuthService (server-backed)', () {
    test('demo login hits the backend and returns the Traveler role',
        () async {
      await AuthService.instance.signIn(
        email: AuthService.demoEmail,
        password: AuthService.demoPassword,
        delay: Duration.zero,
      );
      expect(AuthService.instance.signedIn, isTrue);
      expect(AuthService.instance.isAdmin, isFalse);
    });

    test('admin demo login has the Admin role', () async {
      await AuthService.instance.signIn(
        email: AuthService.demoAdminEmail,
        password: AuthService.demoAdminPassword,
        delay: Duration.zero,
      );
      expect(AuthService.instance.isAdmin, isTrue);
    });

    test('wrong credentials are rejected by the backend', () async {
      await expectLater(
        AuthService.instance.signIn(
          email: 'unknown@test.ph',
          password: 'whatever',
          delay: Duration.zero,
        ),
        throwsA(isA<AuthException>()),
      );
      expect(AuthService.instance.signedIn, isFalse);
    });

    test('sign-up creates the account on the backend', () async {
      await AuthService.instance.signUp(
        name: 'Maria',
        email: 'maria@test.ph',
        password: 'secret1',
        delay: Duration.zero,
      );
      expect(AuthService.instance.signedIn, isTrue);
      // A duplicate email is rejected by the server.
      await expectLater(
        AuthService.instance.signUp(
          name: 'Maria Again',
          email: 'maria@test.ph',
          password: 'secret1',
          delay: Duration.zero,
        ),
        throwsA(isA<AuthException>()),
      );
    });
  });

  group('AppStore server sync', () {
    test('sync pulls reference data with server ids', () async {
      final store = AppStore.instance;
      await AuthService.instance.signIn(
        email: AuthService.demoEmail,
        password: AuthService.demoPassword,
        delay: Duration.zero,
      );
      await store.syncWithServer();

      expect(store.destinations, hasLength(18));
      expect(store.destinations.every((d) => d.serverId != null), isTrue);
      expect(store.vehicles.length, greaterThanOrEqualTo(304));
      expect(store.vehicles.every((v) => v.serverId != null), isTrue);
      expect(store.fuelPrices, hasLength(2));
      // Seed data and server data agree, so nothing was duplicated.
      expect(store.destinationById('calle-crisologo'), isNull);
      expect(
        store.destinations.any((d) => d.name == 'Calle Crisologo'),
        isTrue,
      );
    });

    test('saving a trip pushes it and adopts the server id', () async {
      final store = AppStore.instance;
      await AuthService.instance.signIn(
        email: AuthService.demoEmail,
        password: AuthService.demoPassword,
        delay: Duration.zero,
      );
      await store.syncWithServer();

      final vehicle = store.vehicles.first;
      final stops = [
        for (final name in const ['Calle Crisologo', 'Bantay Bell Tower'])
          store.destinations.firstWhere((d) => d.name == name),
      ];
      store.saveTrip(Trip(
        id: 'trip-local-1',
        name: 'Synced Trip',
        stops: [
          for (var i = 0; i < stops.length; i++)
            TripStop(destination: stops[i], order: i + 1),
        ],
        vehicle: vehicle,
        fuelType: vehicle.fuelType,
        fuelPricePerLitre: store.fuelPriceFor(vehicle.fuelType).pricePerLitre,
        totalDistanceKm: 2,
        travelTimeMin: 3,
        predictedFuelL: 0.2,
        expense: 12.5,
        createdAt: DateTime.now(),
      ));

      // The push synced the trip: the server (which echoes the client id in
      // tests) now owns it.
      expect(store.currentTrip?.id, 'trip-local-1');
      expect(store.currentTrip?.stops, hasLength(2));
      expect(store.trips.any((t) => t.id == 'trip-local-1'), isTrue);
    });

    test('status changes push through to the backend', () async {
      final store = AppStore.instance;
      await AuthService.instance.signIn(
        email: AuthService.demoEmail,
        password: AuthService.demoPassword,
        delay: Duration.zero,
      );
      await store.syncWithServer();

      // Fully online: nothing survives from an earlier test, so create the
      // trip this test re-statuses.
      final vehicle = store.vehicles.first;
      final stops = [
        for (final name in const ['Calle Crisologo', 'Bantay Bell Tower'])
          store.destinations.firstWhere((d) => d.name == name),
      ];
      await store.saveTrip(Trip(
        id: 'trip-status-1',
        name: 'Status Trip',
        stops: [
          for (var i = 0; i < stops.length; i++)
            TripStop(destination: stops[i], order: i + 1),
        ],
        vehicle: vehicle,
        fuelType: vehicle.fuelType,
        fuelPricePerLitre: store.fuelPriceFor(vehicle.fuelType).pricePerLitre,
        totalDistanceKm: 2,
        travelTimeMin: 3,
        predictedFuelL: 0.2,
        expense: 12.5,
        createdAt: DateTime.now(),
      ));

      final trip = store.currentTrip!;
      // Completed trips move to History, so they stop being the "current" one.
      store.setTripStatus(trip.id, TripStatus.completed);
      expect(store.tripById(trip.id)!.status, TripStatus.completed);

      store.deleteTrip(trip.id);
      expect(store.tripById(trip.id), isNull);
    });
  });

  group('Real backend response shapes', () {
    /// A captured `POST /trips` 201 body from the real backend. Postgres
    /// NUMERIC columns (`start_lat`/`start_lon`) leaked through JSON encoding
    /// as strings on this shape, and the app threw
    /// `type 'String' is not a subtype of type 'num'` — mid-save, after the
    /// server had already written the trip, which is why saving "failed"
    /// while the trip appeared anyway.
    final realCreateResponse = <String, dynamic>{
      'trip_id': 140,
      'user_id': 76,
      'vehicle_id': 348,
      'fuel_price_id': 3,
      'name': 'Shape Probe',
      'status': 'planned',
      'total_distance_km': 9.2101876465857,
      'travel_time_min': 14,
      'predicted_fuel_l': 0.147363002345371,
      'trip_expense': 9.2101876465857,
      'fuel_type': 'gasoline',
      'fuel_price_per_litre': 62.5,
      'rated_efficiency_snapshot': 62.5,
      'created_at': '2026-12-01T06:18:11.807717+00:00',
      'start_lat': '17.5754',
      'start_lon': '120.3875',
      'start_name': 'Current location',
      'start': {
        'latitude': 17.5754,
        'longitude': 120.3875,
        'name': 'Current location',
      },
      'stops': [
        {
          'destination_id': 1055,
          'stop_order': 1,
          'name': 'Caoayan Agri-fishery Park',
          'category': 'Park / Recreation',
          'town': null,
          'latitude': 17.536307,
          'longitude': 120.3718737,
        },
        {
          'destination_id': 997,
          'stop_order': 2,
          'name': 'Hotel Felicidad',
          'category': 'Hotel / Accommodation',
          'town': 'Vigan City',
          'latitude': 17.5735,
          'longitude': 120.3878,
        },
      ],
    };

    /// Serves the captured response for POST /trips and the reference data
    /// that matches its ids, so the store parses exactly what production
    /// sends.
    test('saveTrip parses the real 201 response, string coords included',
        () async {
      ApiClient.debugInstance = ApiClient.forTest(
        httpClient: RealShapeBackend(realCreateResponse),
      );
      AuthService.instance.signOut();
      final store = AppStore.instance;
      await AuthService.instance.signIn(
        email: AuthService.demoEmail,
        password: AuthService.demoPassword,
        delay: Duration.zero,
      );
      await store.syncWithServer();

      final vehicle = store.vehicles.first;
      final stops = [
        for (final id in const ['destination-1055', 'destination-997'])
          store.destinationById(id)!,
      ];
      await store.saveTrip(Trip(
        id: 'trip-shape-1',
        name: 'Shape Trip',
        stops: [
          for (var i = 0; i < stops.length; i++)
            TripStop(destination: stops[i], order: i + 1),
        ],
        vehicle: vehicle,
        fuelType: vehicle.fuelType,
        fuelPricePerLitre: 62.5,
        totalDistanceKm: 2,
        travelTimeMin: 3,
        predictedFuelL: 0.2,
        expense: 12.5,
        createdAt: DateTime.now(),
        start: const Destination(
          id: 'start-location',
          name: 'Current location',
          category: 'Starting location',
          town: '',
          latitude: 17.5754,
          longitude: 120.3875,
        ),
      ));

      // The response was interpreted, not rejected: the trip adopts the
      // server id and keeps its starting location.
      expect(store.currentTrip?.id, '140');
      expect(store.currentTrip?.stops, hasLength(2));
      expect(store.currentTrip?.fuelPricePerLitre, 62.5);
      expect(store.currentTrip?.start?.latitude, 17.5754);
      expect(store.currentTrip?.start?.longitude, 120.3875);
    });
  });

  group('Model JSON round-trips', () {
    test('Trip survives a JSON round-trip', () {
      final destination = fakeSeedDestinations.first;
      final vehicle = fakeSeedVehicles.first;
      final trip = Trip(
        id: '7',
        name: 'Round Trip',
        stops: [TripStop(destination: destination, order: 1)],
        vehicle: vehicle,
        fuelType: vehicle.fuelType,
        fuelPricePerLitre: 62.5,
        totalDistanceKm: 12.5,
        travelTimeMin: 19,
        predictedFuelL: 0.9,
        expense: 56.25,
        createdAt: DateTime(2026, 11, 28, 8),
        status: TripStatus.completed,
      );

      final restored = Trip.fromJson(trip.toJson());
      expect(restored.id, '7');
      expect(restored.status, TripStatus.completed);
      expect(restored.stops.single.destination.name, destination.name);
      expect(restored.vehicle.type, vehicle.type);
    });

    test('Destination and Vehicle round-trips keep the server id', () {
      final destination = fakeSeedDestinations.first;
      final json = destination.copyWith(serverId: 42).toJson();
      expect(Destination.fromJson(json).serverId, 42);

      final vehicle = fakeSeedVehicles.first;
      final vehicleJson = vehicle.copyWith(serverId: 7).toJson();
      final restoredVehicle = Vehicle.fromJson(vehicleJson);
      expect(restoredVehicle.serverId, 7);
      expect(restoredVehicle.ratedKmPerLitre, vehicle.ratedKmPerLitre);
    });
  });
}

/// Serves the captured real-backend `POST /trips` response plus the reference
/// data whose ids match it, so the store parses exactly what production sends.
class RealShapeBackend extends http.BaseClient {
  RealShapeBackend(this.createResponse);

  final Map<String, dynamic> createResponse;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    dynamic body;
    if (request.method == 'POST' && request.url.path == '/trips') {
      body = createResponse;
    } else if (request.url.path == '/destinations') {
      body = [
        {
          'destination_id': 1055,
          'id': 'destination-1055',
          'name': 'Caoayan Agri-fishery Park',
          'category': 'Park / Recreation',
          'town': '',
          'latitude': 17.536307,
          'longitude': 120.3718737,
          'verification_status': 'approved',
        },
        {
          'destination_id': 997,
          'id': 'destination-997',
          'name': 'Hotel Felicidad',
          'category': 'Hotel / Accommodation',
          'town': 'Vigan City',
          'latitude': 17.5735,
          'longitude': 120.3878,
          'verification_status': 'approved',
        },
      ];
    } else if (request.url.path == '/vehicles') {
      body = [
        {
          'vehicle_id': 348,
          'vehicle_type': 'sedan',
          'fuel_type': 'gasoline',
          'rated_efficiency': 10.0,
          'vehicle_name': 'TOYOTA Corolla',
        },
      ];
    } else if (request.url.path == '/fuel-prices') {
      body = [
        {
          'fuel_type': 'gasoline',
          'price_per_liter': 62.5,
          'updated_at': '2026-12-01T00:00:00.000',
        },
      ];
    } else if (request.url.path == '/trips') {
      body = <Map<String, dynamic>>[];
    } else if (request.method == 'POST' && request.url.path == '/auth/login') {
      body = {
        'access_token': 'token-shape',
        'token_type': 'bearer',
        'user': {
          'user_id': 76,
          'name': 'Juan Dela Cruz',
          'email': 'juan@smartour.ph',
          'role': 'Traveler',
        },
      };
    } else {
      body = null;
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}
