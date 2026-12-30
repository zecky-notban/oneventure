import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/utils/trip_estimator.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'gps_service.dart';
import 'models.dart';

/// Server is the source of truth (no device cache); writes push optimistically except [saveTrip].
class AppStore extends ChangeNotifier {
  AppStore._() {
    AuthService.instance.addListener(_onAuthChanged);
  }

  static final AppStore instance = AppStore._();

  Future<void>? _syncInFlight;

  List<Destination> _destinations = [];
  List<Vehicle> _vehicles = [];
  Map<FuelType, FuelPrice> _fuelPrices = {};
  final List<Trip> _trips = [];
  final Map<String, int> _myRatings = {};
  Trip? _currentTrip;

  /// Session-only: resets when the app restarts.
  String? _selectedVehicleId;
  bool _loading = false;

  bool get loading => _loading;
  String? get selectedVehicleId => _selectedVehicleId;

  Vehicle? get selectedVehicle {
    final id = _selectedVehicleId;
    return id == null ? null : vehicleById(id);
  }

  Future<void> selectVehicle(Vehicle vehicle) async {
    _selectedVehicleId = vehicle.id;
    notifyListeners();
  }

  List<Destination> get destinations => List.unmodifiable(_destinations);
  List<Vehicle> get vehicles => List.unmodifiable(_vehicles);
  List<FuelPrice> get fuelPrices => List.unmodifiable(_fuelPrices.values);
  List<Trip> get trips => List.unmodifiable(_trips);
  Trip? get currentTrip => _currentTrip;

  List<Trip> get activeTrips =>
      _trips.where((t) => t.status == TripStatus.planned).toList(growable: false);

  List<Trip> get tripHistory =>
      _trips.where((t) => t.status.isHistory).toList(growable: false);

  Trip? tripById(String id) {
    for (final trip in _trips) {
      if (trip.id == id) return trip;
    }
    return null;
  }

  List<Destination> get restaurants =>
      _destinations.where((d) => d.isRestaurant).toList(growable: false);

  Destination? destinationById(String id) {
    for (final destination in _destinations) {
      if (destination.id == id) return destination;
    }
    return null;
  }

  Vehicle? vehicleById(String id) {
    for (final vehicle in _vehicles) {
      if (vehicle.id == id) return vehicle;
    }
    return null;
  }

  FuelPrice fuelPriceFor(FuelType fuelType) =>
      _fuelPrices[fuelType] ??
      FuelPrice(
        fuelType: fuelType,
        pricePerLitre: 0,
        updatedAt: DateTime.now(),
      );

  /// Falls back to the legacy single price only when the station has no per-product prices.
  double? stationPriceFor(Destination station) =>
      station.priceForFuelType(selectedVehicle?.fuelType ?? FuelType.gasoline);

  /// Price used to sort stations: the selected vehicle's fuel, otherwise the cheapest product.
  double? stationSortPrice(Destination station) =>
      stationPriceFor(station) ?? station.lowestStationPrice;

  List<Destination> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return destinations;
    return _destinations
        .where(
          (d) =>
              d.name.toLowerCase().contains(q) ||
              d.category.toLowerCase().contains(q) ||
              d.town.toLowerCase().contains(q) ||
              (d.address ?? '').toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  /// Fetches all data from the backend (no device cache).
  Future<void> initialize() async {
    _loading = true;
    notifyListeners();
    await syncWithServer();
  }

  /// Concurrent callers share the in-flight sync.
  Future<void> syncWithServer() {
    final inFlight = _syncInFlight;
    if (inFlight != null) return inFlight;
    _loading = true;
    notifyListeners();
    final future = _runSync();
    _syncInFlight = future;
    return future;
  }

  Future<void> _runSync() async {
    try {
      final destinations = await ApiClient.instance.getDestinations();
      final vehicles = await ApiClient.instance.getVehicles();
      final fuel = await ApiClient.instance.getFuelPrices();
      _mergeDestinations(destinations.cast<Map<String, dynamic>>());
      _mergeVehicles(vehicles.cast<Map<String, dynamic>>());
      _mergeFuelPrices(fuel.cast<Map<String, dynamic>>());

      final auth = AuthService.instance;
      if (auth.signedIn) {
        final trips = await ApiClient.instance.getTrips();
        _mergeTrips(trips.cast<Map<String, dynamic>>());
      }
      notifyListeners();
    } on ApiException {
      // Unreachable server: keep the last fetched data and let screens show the error.
    } finally {
      _syncInFlight = null;
      _loading = false;
      notifyListeners();
    }
  }

  void _onAuthChanged() {
    final auth = AuthService.instance;
    if (auth.signedIn) {
      unawaited(syncWithServer());
    }
  }

  Destination? _destinationByServerId(int serverId) {
    for (final destination in _destinations) {
      if (destination.serverId == serverId) return destination;
    }
    return null;
  }

  Vehicle? _vehicleByServerId(int serverId) {
    for (final vehicle in _vehicles) {
      if (vehicle.serverId == serverId) return vehicle;
    }
    return null;
  }

  void _mergeDestinations(List<Map<String, dynamic>> rows) {
    final server = [
      for (final row in rows) AppStore.destinationFromServer(row),
    ];
    // Merge (not replace) ratings so an in-flight local rating is not clobbered by a stale sync.
    for (final row in rows) {
      final sid = (row['destination_id'] as num).toInt();
      if (row['my_rating'] != null) {
        _myRatings['destination-$sid'] = (row['my_rating'] as num).toInt();
      }
    }
    // Keep local-only rows, but let the server win for matching places.
    final localOnly = [
      for (final destination in _destinations)
        if (destination.serverId == null &&
            !server.any((s) => s.name == destination.name))
          destination,
    ];
    _destinations = [...server, ...localOnly];
    _relinkTrips();
  }

  /// Public so LGU Admin screens can parse the same API row shape.
  static Destination destinationFromServer(Map<String, dynamic> row) {
    final serverId = (row['destination_id'] as num).toInt();
    return Destination(
      id: 'destination-$serverId',
      serverId: serverId,
      name: row['name'] as String,
      category: row['category'] as String,
      town: (row['town'] ?? '') as String,
      address: row['address'] as String?,
      description: (row['description'] ?? '') as String,
      latitude: (row['latitude'] as num).toDouble(),
      longitude: (row['longitude'] as num).toDouble(),
      rating: (row['rating'] as num?)?.toDouble() ?? 0,
      ratingCount: (row['rating_count'] as num?)?.toInt() ?? 0,
      openingHours: row['opening_hours'] as String?,
      closedDays: row['closed_days'] as String?,
      website: row['website'] as String?,
      phone: row['phone'] as String?,
      // Server is the source of truth for auto-itinerary cost fields; do not drop them.
      estimatedVisitMinutes:
          (row['estimated_visit_minutes'] as num?)?.toInt(),
      entranceFeePhp: (row['entrance_fee_php'] as num?)?.toDouble(),
      avgMealCostPhp: (row['avg_meal_cost_php'] as num?)?.toDouble(),
      lodgingCostPerNightPhp:
          (row['lodging_cost_per_night_php'] as num?)?.toDouble(),
      fuelPricePhp: (row['fuel_price_php'] as num?)?.toDouble(),
      stationPrices: {
        for (final entry in (row['station_prices'] is Map
                ? (row['station_prices'] as Map).entries
                : const <MapEntry<Object?, Object?>>[]))
          if (entry.key is String && entry.value is num)
            entry.key as String: (entry.value as num).toDouble(),
      },
      ownerUserId: (row['owner_user_id'] as num?)?.toInt(),
      images: [
        for (final image in (row['images'] is List
            ? row['images'] as List
            : const []))
          if (image is Map)
            ListingImage.fromJson(Map<String, dynamic>.from(image)),
      ],
      menu: [
        for (final item in (row['menu'] is List ? row['menu'] as List : const []))
          if (item is Map) MenuItem.fromJson(Map<String, dynamic>.from(item)),
      ],
      rates: [
        for (final rate in (row['rates'] is List ? row['rates'] as List : const []))
          if (rate is Map) PlaceRate.fromJson(Map<String, dynamic>.from(rate)),
      ],
      verificationStatus: row['verification_status'] as String?,
      lguStatus: row['lgu_status'] as String?,
      lguRemarks: row['lgu_remarks'] as String?,
      adminRemarks: row['admin_remarks'] as String?,
    );
  }

  /// Adds map-discovered places so markers stay tappable/selectable; existing rows win.
  void registerDiscoveredDestinations(Iterable<Destination> discovered) {
    final known = {for (final destination in _destinations) destination.id};
    final additions = <Destination>[];
    for (final destination in discovered) {
      if (known.add(destination.id)) additions.add(destination);
    }
    if (additions.isEmpty) return;
    _destinations = [..._destinations, ...additions];
    _relinkTrips();
    notifyListeners();
  }

  void _mergeVehicles(List<Map<String, dynamic>> rows) {
    final server = [for (final row in rows) _vehicleFromServer(row)];
    final localOnly = [
      for (final vehicle in _vehicles)
        if (vehicle.serverId == null &&
            !server.any((s) =>
                _vehicleTypeSlug(s) == _vehicleTypeSlug(vehicle) &&
                s.fuelType == vehicle.fuelType))
          vehicle,
    ];
    _vehicles = [...server, ...localOnly];
  }

  Vehicle _vehicleFromServer(Map<String, dynamic> row) {
    final serverId = (row['vehicle_id'] as num).toInt();
    final type = row['vehicle_type'] as String;
    final displayName =
        (row['vehicle_name'] as String?) ?? _vehicleDisplayType(type);
    return Vehicle(
      id: 'vehicle-$serverId',
      serverId: serverId,
      type: displayName,
      vehicleType: type,
      fuelType: FuelType.values.firstWhere(
        (f) => f.name == (row['fuel_type'] as String? ?? 'gasoline'),
        orElse: () => FuelType.gasoline,
      ),
      ratedKmPerLitre: (row['rated_efficiency'] as num).toDouble(),
      make: row['make'] as String?,
      model: row['model'] as String?,
      modelYear: (row['model_year'] as num?)?.toInt(),
      engineDisplacementCc: (row['engine_displacement_cc'] as num?)?.toInt(),
      transmission: row['transmission'] as String?,
    );
  }

  String _vehicleDisplayType(String slug) => switch (slug) {
        'motorcycle' => 'Motorcycle',
        'sedan' => 'Sedan / Car',
        'suv' => 'SUV',
        'mpv' => 'MPV',
        'pickup' => 'Pickup',
        'van' => 'Van',
        _ => slug,
      };

  void _mergeFuelPrices(List<Map<String, dynamic>> rows) {
    final prices = <FuelType, FuelPrice>{};
    for (final row in rows) {
      final fuelType = FuelType.values.firstWhere(
        (f) => f.name == (row['fuel_type'] as String? ?? ''),
        orElse: () => FuelType.gasoline,
      );
      prices[fuelType] = FuelPrice(
        fuelType: fuelType,
        pricePerLitre: (row['price_per_liter'] as num).toDouble(),
        updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? '') ??
            DateTime.now(),
      );
    }
    if (prices.isNotEmpty) _fuelPrices = prices;
  }

  void _mergeTrips(List<Map<String, dynamic>> rows) {
    // The server wins: trips it does not list are removed locally.
    final serverTrips = <Trip>[];
    for (final row in rows) {
      final trip = _tripFromServer(row);
      if (trip != null) serverTrips.add(trip);
    }
    _trips
      ..clear()
      ..addAll(serverTrips);
    _ensureCurrentTrip();
  }

  /// Returns null when a referenced destination or vehicle is missing locally.
  Trip? _tripFromServer(Map<String, dynamic> data) {
    // Accept backend integer ids or client id strings.
    final id = data['trip_id'].toString();
    final vehicle =
        _vehicleByServerId((data['vehicle_id'] as num).toInt());
    if (vehicle == null) return null;
    final stops = <TripStop>[];
    for (final stop in (data['stops'] as List<dynamic>)) {
      final map = stop as Map<String, dynamic>;
      final destination = _destinationByServerId(
        (map['destination_id'] as num?)?.toInt() ?? -1,
      );
      if (destination == null) return null;
      stops.add(TripStop(
        destination: destination,
        // stop_order is NOT NULL on the server, but fall back to list position if missing.
        order: (map['stop_order'] as num?)?.toInt() ?? stops.length + 1,
      ));
    }
    return Trip(
      id: id,
      name: data['name'] as String? ?? 'Trip',
      stops: stops,
      vehicle: vehicle,
      fuelType: FuelType.values.firstWhere(
        (f) => f.name == (data['fuel_type'] as String? ?? 'gasoline'),
        orElse: () => FuelType.gasoline,
      ),
      // Degrade missing snapshot numbers to 0 instead of failing the whole sync.
      fuelPricePerLitre: _num(data, 'fuel_price_per_litre'),
      totalDistanceKm: _num(data, 'total_distance_km'),
      travelTimeMin: _int(data, 'travel_time_min'),
      predictedFuelL: _num(data, 'predicted_fuel_l'),
      expense: _num(data, 'trip_expense'),
      createdAt: DateTime.tryParse(data['created_at'] as String? ?? '') ??
          DateTime.now(),
      status: TripStatus.values.firstWhere(
        (s) => s.name == (data['status'] as String? ?? 'planned'),
        orElse: () => TripStatus.planned,
      ),
      start: _startFromServer(data),
    );
  }

  static double _num(Map<String, dynamic> data, String key) =>
      (data[key] as num?)?.toDouble() ?? 0;

  static int _int(Map<String, dynamic> data, String key) =>
      (data[key] as num?)?.toInt() ?? 0;

  Destination? _startFromServer(Map<String, dynamic> data) {
    // Accept legacy nested start object from older deployments/cached responses.
    final lat = _doubleOf(data['start_lat']) ??
        _doubleOf((data['start'] as Map<String, dynamic>?)?['latitude']);
    final lon = _doubleOf(data['start_lon']) ??
        _doubleOf((data['start'] as Map<String, dynamic>?)?['longitude']);
    if (lat == null || lon == null) return null;
    return Destination(
      id: 'start-location',
      name: (data['start_name'] as String?) ??
          (data['start'] as Map<String, dynamic>?)?['name'] as String? ??
          'Starting location',
      category: 'Starting location',
      town: '',
      latitude: lat,
      longitude: lon,
    );
  }

  /// Postgres NUMERIC may arrive as strings; accept both to avoid cast errors during trip save.
  static double? _doubleOf(Object? value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  /// Relinks stops to current destination instances so pushes carry fresh server ids.
  void _relinkTrips() {
    Destination resolve(Destination candidate) {
      if (candidate.serverId != null) {
        return _destinationByServerId(candidate.serverId!) ?? candidate;
      }
      final byId = destinationById(candidate.id);
      if (byId != null) return byId;
      // Sync replaced local ids with server ids; re-match by name.
      for (final destination in _destinations) {
        if (destination.name == candidate.name) return destination;
      }
      return candidate;
    }

    for (var index = 0; index < _trips.length; index++) {
      final trip = _trips[index];
      var changed = false;
      final relinked = <TripStop>[];
      for (final stop in trip.stops) {
        final destination = resolve(stop.destination);
        changed = changed || !identical(destination, stop.destination);
        relinked.add(TripStop(destination: destination, order: stop.order));
      }
      if (changed) {
        _trips[index] = trip.copyWith(stops: relinked);
      }
    }
    if (_currentTrip != null) {
      _currentTrip = tripById(_currentTrip!.id) ?? _currentTrip;
    }
  }

  void _ensureCurrentTrip() {
    if (_trips.isEmpty) return;
    final current = _currentTrip;
    if (current != null && tripById(current.id) != null) {
      _currentTrip = tripById(current.id);
      return;
    }
    if (current == null) {
      _currentTrip = activeTrips.isEmpty ? null : activeTrips.first;
    }
  }

  int? myRatingFor(String destinationId) => _myRatings[destinationId];

  double ratingFor(Destination destination) => destination.rating;

  int ratingCountFor(Destination destination) => destination.ratingCount;

  void rateDestination(String destinationId, int stars) {
    final clamped = stars.clamp(1, 5);
    final idx = _destinations.indexWhere((d) => d.id == destinationId);
    final oldMine = _myRatings[destinationId];
    if (idx >= 0) {
      final d = _destinations[idx];
      int newCount;
      double newRating;
      if (oldMine == null) {
        newCount = d.ratingCount + 1;
        newRating = d.ratingCount == 0
            ? clamped.toDouble()
            : (d.rating * d.ratingCount + clamped) / newCount;
      } else {
        newCount = d.ratingCount;
        newRating = newCount == 0
            ? clamped.toDouble()
            : (d.rating * newCount - oldMine + clamped) / newCount;
      }
      _destinations[idx] = d.copyWith(rating: newRating, ratingCount: newCount);
    }
    _myRatings[destinationId] = clamped;
    notifyListeners();

    final numericId = int.tryParse(destinationId.replaceFirst('destination-', ''));
    if (numericId != null && AuthService.instance.signedIn) {
      unawaited(_pushRating(numericId, clamped, destinationId));
    }
  }

  Future<void> _pushRating(int numericId, int stars, String destinationId) async {
    try {
      final row = await ApiClient.instance.rateDestination(numericId, stars);
      final updated = AppStore.destinationFromServer(row);
      final idx = _destinations.indexWhere((d) => d.id == updated.id);
      if (idx >= 0) _destinations[idx] = updated;
      if (row['my_rating'] != null) {
        _myRatings[destinationId] = (row['my_rating'] as num).toInt();
      }
      notifyListeners();
    } catch (_) {
      // Keep the optimistic local state when offline.
    }
  }

  void clearRating(String destinationId) {
    if (_myRatings.remove(destinationId) == null) return;
    notifyListeners();
    final numericId = int.tryParse(destinationId.replaceFirst('destination-', ''));
    if (numericId != null && AuthService.instance.signedIn) {
      unawaited(ApiClient.instance.clearDestinationRating(numericId));
      unawaited(syncWithServer());
    }
  }

  void addDestination(Destination destination) {
    _destinations = [..._destinations, destination];
    notifyListeners();
    unawaited(() async {
      try {
        final data = await ApiClient.instance.createDestination(
          _destinationBody(destination),
        );
        _applyServerId(
          localId: destination.id,
          serverId: (data['destination_id'] as num).toInt(),
          isDestination: true,
        );
      } on ApiException {
        // Next sync re-reads the catalog; this optimistic row will not survive it.
      }
    }());
  }

  void updateDestination(Destination destination) {
    _destinations = [
      for (final d in _destinations)
        if (d.id == destination.id) destination else d,
    ];
    notifyListeners();
    final serverId = destination.serverId;
    if (serverId == null) return;
    unawaited(() async {
      try {
        await ApiClient.instance.updateDestination(
          serverId,
          _destinationBody(destination),
        );
      } on ApiException {
        // Corrected by the next sync.
      }
    }());
  }

  void deleteDestination(String id) {
    _destinations = _destinations.where((d) => d.id != id).toList();
    notifyListeners();
    final serverId = int.tryParse(id.replaceFirst('destination-', ''));
    if (serverId == null) return;
    unawaited(
      ApiClient.instance.deleteDestination(serverId).catchError((_) {}),
    );
  }

  void addVehicle(Vehicle vehicle) {
    _vehicles = [..._vehicles, vehicle];
    notifyListeners();
    unawaited(() async {
      try {
        final data = await ApiClient.instance.createVehicle(_vehicleBody(vehicle));
        _applyServerId(
          localId: vehicle.id,
          serverId: (data['vehicle_id'] as num).toInt(),
          isDestination: false,
        );
      } on ApiException {
        // Corrected by the next sync.
      }
    }());
  }

  void updateVehicle(Vehicle vehicle) {
    _vehicles = [
      for (final v in _vehicles)
        if (v.id == vehicle.id) vehicle else v,
    ];
    notifyListeners();
    final serverId = vehicle.serverId;
    if (serverId == null) return;
    unawaited(() async {
      try {
        await ApiClient.instance.updateVehicle(serverId, _vehicleBody(vehicle));
      } on ApiException {
        // Corrected by the next sync.
      }
    }());
  }

  void deleteVehicle(String id) {
    _vehicles = _vehicles.where((v) => v.id != id).toList();
    notifyListeners();
    final serverId = int.tryParse(id.replaceFirst('vehicle-', ''));
    if (serverId == null) return;
    unawaited(
      ApiClient.instance.deleteVehicle(serverId).catchError((_) {}),
    );
  }

  void updateFuelPrice(FuelType fuelType, double pricePerLitre) {
    _fuelPrices = {
      ..._fuelPrices,
      fuelType: FuelPrice(
        fuelType: fuelType,
        pricePerLitre: pricePerLitre,
        updatedAt: DateTime.now(),
      ),
    };
    notifyListeners();
    unawaited(() async {
      try {
        await ApiClient.instance.updateFuelPrice(fuelType.name, pricePerLitre);
      } on ApiException {
        // Corrected by the next sync.
      }
    }());
  }

  /// Awaits the server and rolls back on failure; retries once because trips are keyed by client id.
  Future<void> saveTrip(Trip trip) async {
    _trips.insert(0, trip);
    _currentTrip = trip;
    notifyListeners();
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final data = await _pushTripCreate(trip);
        _absorbServerTrip(data, previousId: trip.id);
        return;
      } on ApiException catch (error) {
        final retryable = error.isNetworkError && attempt < 2;
        if (!retryable) {
          _trips.removeWhere((t) => t.id == trip.id);
          if (_currentTrip?.id == trip.id) {
            _currentTrip = activeTrips.isEmpty ? null : activeTrips.first;
          }
          notifyListeners();
          rethrow;
        }
      }
    }
  }

  void replaceTrip(Trip trip) {
    final index = _trips.indexWhere((t) => t.id == trip.id);
    if (index == -1) {
      saveTrip(trip);
      return;
    }
    _trips[index] = trip;
    if (_currentTrip?.id == trip.id) _currentTrip = trip;
    notifyListeners();
    // Optimistic: failed pushes are corrected by the next sync.
    unawaited(_pushTripUpdate(trip).catchError((_) {}));
  }

  void setCurrentTrip(Trip? trip) {
    _currentTrip = trip;
    notifyListeners();
  }

  void deleteTrip(String id) {
    _trips.removeWhere((t) => t.id == id);
    if (_currentTrip?.id == id) {
      _currentTrip = activeTrips.isEmpty ? null : activeTrips.first;
    }
    notifyListeners();
    final serverId = int.tryParse(id);
    if (serverId == null) return; // local-only trip, nothing to push
    unawaited(
      ApiClient.instance.deleteTrip(serverId).catchError((_) {}),
    );
  }

  /// Read-only stop standing in for the device position as a route start.
  static Destination currentLocationStop(GpsFix fix) => Destination(
        id: 'current-location',
        name: 'Current location',
        category: 'Starting location',
        town: '',
        latitude: fix.latitude,
        longitude: fix.longitude,
      );

  /// Re-estimates from [start] against today's fuel price; historical trips are never re-estimated.
  Trip? estimateTripFrom(String tripId, Destination start) {
    final trip = tripById(tripId);
    if (trip == null || trip.stops.isEmpty) return null;
    if (trip.status.isHistory) return trip;

    final vehicle = vehicleById(trip.vehicle.id) ?? trip.vehicle;
    final price = fuelPriceFor(trip.fuelType);
    final estimate = TripEstimator.estimate(
      stops: trip.destinations,
      vehicle: vehicle,
      fuelPrice: price,
      optimizeRoute: false,
      start: start,
    );
    final updated = trip.copyWith(
      stops: estimate.stops,
      vehicle: vehicle,
      fuelPricePerLitre: price.pricePerLitre,
      totalDistanceKm: estimate.distanceKm,
      travelTimeMin: estimate.travelTimeMin,
      predictedFuelL: estimate.litres,
      expense: estimate.expense,
      start: start,
    );
    replaceTrip(updated);
    return updated;
  }

  /// Rebuilds stops and estimates, preserving the current order rather than re-optimizing.
  Trip _withDestinations(Trip trip, List<Destination> destinations) {
    if (destinations.isEmpty) return trip;
    final vehicle = vehicleById(trip.vehicle.id) ?? trip.vehicle;
    final price = FuelPrice(
      fuelType: trip.fuelType,
      pricePerLitre: trip.fuelPricePerLitre,
      updatedAt: trip.createdAt,
    );
    final estimate = TripEstimator.estimate(
      stops: destinations,
      vehicle: vehicle,
      fuelPrice: price,
      optimizeRoute: false,
      start: trip.start,
    );
    return trip.copyWith(
      stops: estimate.stops,
      vehicle: vehicle,
      totalDistanceKm: estimate.distanceKm,
      travelTimeMin: estimate.travelTimeMin,
      predictedFuelL: estimate.litres,
      expense: estimate.expense,
    );
  }

  bool removeStopFromTrip(String tripId, String destinationId) {
    final trip = tripById(tripId);
    if (trip == null || trip.stops.length <= 1) return false;
    final remaining = trip.destinations
        .where((destination) => destination.id != destinationId)
        .toList();
    if (remaining.length == trip.destinations.length) return false;
    replaceTrip(_withDestinations(trip, remaining));
    return true;
  }

  void reorderTrip(String tripId, int oldIndex, int newIndex) {
    final trip = tripById(tripId);
    if (trip == null) return;
    if (oldIndex < 0 || oldIndex >= trip.stops.length) return;
    var target = newIndex;
    if (target < 0) target = 0;
    if (target > trip.stops.length - 1) target = trip.stops.length - 1;
    if (target == oldIndex) return;

    final destinations = trip.destinations.toList();
    final moved = destinations.removeAt(oldIndex);
    destinations.insert(target, moved);
    replaceTrip(_withDestinations(trip, destinations));
  }

  void setTripStatus(String tripId, TripStatus status) {
    final trip = tripById(tripId);
    if (trip == null) return;
    replaceTrip(trip.copyWith(status: status));
    if (status.isHistory && _currentTrip?.id == tripId) {
      _currentTrip = activeTrips.isEmpty ? null : activeTrips.first;
      notifyListeners();
    }
  }

  Trip optimizeTrip(Trip trip) {
    final vehicle = vehicleById(trip.vehicle.id) ?? trip.vehicle;
    final price = FuelPrice(
      fuelType: trip.fuelType,
      pricePerLitre: trip.fuelPricePerLitre,
      updatedAt: trip.createdAt,
    );
    final estimate = TripEstimator.estimate(
      stops: trip.destinations,
      vehicle: vehicle,
      fuelPrice: price,
      start: trip.start,
    );
    return trip.copyWith(
      stops: estimate.stops,
      vehicle: vehicle,
      totalDistanceKm: estimate.distanceKm,
      travelTimeMin: estimate.travelTimeMin,
      predictedFuelL: estimate.litres,
      expense: estimate.expense,
    );
  }

  int? _serverVehicleId(Vehicle vehicle) {
    if (vehicle.serverId != null) return vehicle.serverId;
    final slug = _vehicleTypeSlug(vehicle);
    for (final candidate in _vehicles) {
      if (candidate.serverId != null &&
          _vehicleTypeSlug(candidate) == slug &&
          candidate.fuelType == vehicle.fuelType) {
        return candidate.serverId;
      }
    }
    return null;
  }

  String _vehicleTypeSlug(Vehicle vehicle) {
    if (vehicle.vehicleType.isNotEmpty) return vehicle.vehicleType;
    final type = vehicle.type.toLowerCase();
    if (type.contains('motor') || vehicle.id.contains('motorcycle')) {
      return 'motorcycle';
    }
    if (type.contains('pickup') || vehicle.id.contains('pickup')) return 'pickup';
    if (type.contains('suv') || vehicle.id.contains('suv')) return 'suv';
    if (type.contains('mpv') || type.contains('auv') || vehicle.id.contains('mpv')) {
      return 'mpv';
    }
    if (type.contains('van') || vehicle.id.contains('van')) return 'van';
    return 'sedan';
  }

  List<int>? _serverDestinationIds(Trip trip) {
    final ids = <int>[];
    for (final stop in trip.stops) {
      final serverId = stop.destination.serverId ??
          int.tryParse(stop.destination.id.replaceFirst('destination-', ''));
      if (serverId == null) return null;
      ids.add(serverId);
    }
    return ids;
  }

  void _absorbServerTrip(
    Map<String, dynamic> data, {
    required String previousId,
  }) {
    final synced = _tripFromServer(data);
    if (synced == null) {
      // Trip references an unfetched row; keep the local copy until the next sync.
      return;
    }
    final index = _trips.indexWhere((t) => t.id == previousId);
    if (index == -1) {
      _trips.insert(0, synced);
    } else {
      _trips[index] = synced;
    }
    if (_currentTrip?.id == previousId) _currentTrip = synced;
    notifyListeners();
  }

  Map<String, dynamic> _tripPayload(
    Trip trip,
    int vehicleId,
    List<int> destinationIds,
  ) {
    final payload = <String, dynamic>{
      'vehicle_id': vehicleId,
      'destination_ids': destinationIds,
      'name': trip.name,
      'status': trip.status.name,
      'optimize': false,
      // Idempotency hint for the backend.
      'client_trip_id': trip.id,
    };
    if (trip.start != null) {
      payload['start_lat'] = trip.start!.latitude;
      payload['start_lon'] = trip.start!.longitude;
      if (trip.start!.name.isNotEmpty) payload['start_name'] = trip.start!.name;
    }
    return payload;
  }

  Future<Map<String, dynamic>> _pushTripCreate(Trip trip) async {
    final vehicleId = _serverVehicleId(trip.vehicle);
    final destinationIds = _serverDestinationIds(trip);
    if (vehicleId == null || destinationIds == null) {
      throw ApiException('Reference data is out of date. Reload and retry.');
    }
    return await ApiClient.instance.createTrip(
      _tripPayload(trip, vehicleId, destinationIds),
    );
  }

  Future<void> _pushTripUpdate(Trip trip) async {
    final serverId = int.tryParse(trip.id);
    if (serverId == null) {
      await _pushTripCreate(trip);
      return;
    }
    final vehicleId = _serverVehicleId(trip.vehicle);
    final destinationIds = _serverDestinationIds(trip);
    if (vehicleId == null || destinationIds == null) {
      throw ApiException('Reference data is out of date. Reload and retry.');
    }
    final data = await ApiClient.instance.updateTrip(
      serverId,
      _tripPayload(trip, vehicleId, destinationIds),
    );
    _absorbServerTrip(data, previousId: trip.id);
  }

  Map<String, dynamic> _destinationBody(Destination destination) => {
        'name': destination.name,
        'category': destination.category,
        'latitude': destination.latitude,
        'longitude': destination.longitude,
        'address': destination.address,
        'description': destination.description,
        'town': destination.town,
        'rating': destination.rating,
        'rating_count': destination.ratingCount,
        'opening_hours': destination.openingHours,
        'closed_days': destination.closedDays,
        'website': destination.website,
        'phone': destination.phone,
        'estimated_visit_minutes': destination.estimatedVisitMinutes,
        'entrance_fee_php': destination.entranceFeePhp,
        'avg_meal_cost_php': destination.avgMealCostPhp,
        'lodging_cost_per_night_php': destination.lodgingCostPerNightPhp,
        'fuel_price_php': destination.fuelPricePhp,
      };

  Map<String, dynamic> _vehicleBody(Vehicle vehicle) => {
        'vehicle_type': _vehicleTypeSlug(vehicle),
        'fuel_type': vehicle.fuelType.name,
        'rated_efficiency': vehicle.ratedKmPerLitre,
        'vehicle_name': vehicle.type,
        'make': vehicle.make,
        'model': vehicle.model,
        'model_year': vehicle.modelYear,
        'engine_displacement_cc': vehicle.engineDisplacementCc,
        'transmission': vehicle.transmission,
      };

  void _applyServerId({
    required String localId,
    required int serverId,
    required bool isDestination,
  }) {
    if (isDestination) {
      _destinations = [
        for (final destination in _destinations)
          if (destination.id == localId)
            destination.copyWith(
              id: 'destination-$serverId',
              serverId: serverId,
            )
          else
            destination,
      ];
      _relinkTrips();
      notifyListeners();
      return;
    }
    _vehicles = [
      for (final vehicle in _vehicles)
        if (vehicle.id == localId)
          vehicle.copyWith(id: 'vehicle-$serverId', serverId: serverId)
        else
          vehicle,
    ];
    notifyListeners();
  }
}
