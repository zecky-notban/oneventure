import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'app_store.dart';
import 'itinerary_models.dart';
import 'models.dart';
import 'planner_models.dart';

/// Backend-backed auto-itinerary service.
///
/// The backend owns the ranking, route, fuel prediction, and budget. This class
/// only moves the structured request out and the response back in.
class PlannerService {
  const PlannerService();

  static const PlannerService instance = PlannerService();

  Future<List<ItineraryCandidate>> candidates(
    TripPreferences prefs,
    int vehicleId,
  ) async {
    final data = await ApiClient.instance.getItineraryCandidates(
      prefs.toRequest(vehicleId: vehicleId),
    );
    final items = data['items'] as List<dynamic>? ?? const [];
    return [
      for (final item in items)
        ItineraryCandidate.fromJson(item as Map<String, dynamic>),
    ];
  }

  Future<ItineraryPlan> recommend(
    TripPreferences prefs,
    int vehicleId, {
    List<int>? destinationIds,
  }) async {
    final data = await ApiClient.instance.recommendItinerary(
      prefs.toRequest(
        vehicleId: vehicleId,
        destinationIds: destinationIds,
      ),
    );
    return ItineraryPlan.fromJson(data);
  }

  Future<Map<String, dynamic>> defaults() =>
      ApiClient.instance.getItineraryDefaults();
}

/// Session state for the planner: the structured inputs, the backend's ranked
/// candidates, and the backend's generated itinerary.
///
/// There is no local planning math here. A selection is sent to the backend and
/// the returned plan is rendered as-is.
class PlannerStore extends ChangeNotifier {
  PlannerStore({PlannerService? service, TripPreferences? initial})
      : _service = service ?? PlannerService.instance,
        _prefs = initial ?? TripPreferences.defaults() {
    AppStore.instance.addListener(notifyListeners);
  }

  static PlannerStore? _debugInstance;

  /// The planner state the screens read. Tests swap it via [debugInstance].
  static PlannerStore get instance => _debugInstance ??= PlannerStore();

  /// Test seam: replace the singleton so a fake [PlannerService] can feed the
  /// screens a plan without touching the network.
  @visibleForTesting
  static set debugInstance(PlannerStore? store) => _debugInstance = store;

  final PlannerService _service;

  TripPreferences _prefs;
  final Set<int> _selected = {};

  /// Id of the saved trip the Planner and the Track tab follow.
  String? _selectedPlanId;

  List<ItineraryCandidate> _recommendations = const [];
  ItineraryPlan? _itinerary;
  BudgetBreakdown _budget = BudgetBreakdown.empty;
  Map<String, dynamic> _defaults = const {};

  bool _loading = false;
  bool _generating = false;
  String? _error;

  TripPreferences get preferences => _prefs;
  List<ItineraryCandidate> get recommendations => _recommendations;
  ItineraryPlan? get itinerary => _itinerary;
  BudgetBreakdown get budget => _budget;
  Map<String, dynamic> get defaults => _defaults;
  bool get loading => _loading;
  bool get generating => _generating;
  String? get error => _error;

  bool get hasPlan => _itinerary != null && _itinerary!.stops.isNotEmpty;

  /// Backend id of the selected vehicle, or null when the catalog has none.
  int? get vehicleServerId => _prefs.vehicle?.serverId;

  int get selectedCount => _selected.length;

  List<int> get selectedIds => List.unmodifiable(_selected);

  /// The Traveler's picks resolved against the synced catalog.
  List<Destination> get selectedAttractions {
    final app = AppStore.instance;
    return [
      for (final destination in app.destinations)
        if (_selected.contains(destination.serverId)) destination,
    ];
  }

  /// Saved plans are backend trips: the database is the source of truth.
  List<Trip> get savedPlans => AppStore.instance.trips;

  Trip? get upcomingPlan {
    final active = AppStore.instance.activeTrips;
    return active.isEmpty ? null : active.first;
  }

  /// The saved trip the Planner and the Track tab both follow.
  ///
  /// The Planner sets it when a trip is selected. Until then, or when that
  /// trip is gone, the newest saved trip is used so both tabs always agree.
  Trip? get selectedPlan {
    final plans = savedPlans;
    if (plans.isEmpty) return null;
    final id = _selectedPlanId;
    if (id != null) {
      for (final plan in plans) {
        if (plan.id == id) return plan;
      }
    }
    return plans.first;
  }

  /// Makes [plan] the trip the Planner and the Track tab follow.
  void selectPlan(Trip? plan) {
    _selectedPlanId = plan?.id;
    notifyListeners();
  }

  /// Resolves a destination slug or backend id to its primary key.
  int? _serverIdOf(Object id) {
    if (id is int) return id;
    if (id is String) {
      final parsed = int.tryParse(id.replaceFirst('destination-', ''));
      if (parsed != null) return parsed;
      return AppStore.instance.destinationById(id)?.serverId;
    }
    return null;
  }

  bool isSelected(Object id) {
    final serverId = _serverIdOf(id);
    return serverId != null && _selected.contains(serverId);
  }

  void toggleDestination(Object id) {
    final serverId = _serverIdOf(id);
    if (serverId == null) {
      _error = 'This destination is not available yet. Reload and try again.';
      notifyListeners();
      return;
    }
    if (!_selected.remove(serverId)) _selected.add(serverId);
    _invalidatePlan();
    notifyListeners();
  }

  void removeDestination(Object id) {
    final serverId = _serverIdOf(id);
    if (serverId == null || !_selected.remove(serverId)) return;
    _invalidatePlan();
    notifyListeners();
  }

  void updatePreferences(TripPreferences prefs) {
    _prefs = prefs;
    _recommendations = const [];
    _invalidatePlan();
    notifyListeners();
  }

  void _invalidatePlan() {
    _itinerary = null;
    _budget = BudgetBreakdown.empty;
  }

  Future<void> loadDefaults() async {
    try {
      _defaults = await _service.defaults();
      notifyListeners();
    } on ApiException {
      // Defaults only explain a cost; the plan still works without them.
    }
  }

  /// Asks the backend to rank destinations for the current inputs.
  Future<void> load() async {
    if (_loading) return;
    final vehicleId = vehicleServerId;
    if (vehicleId == null) {
      _error = 'Choose a vehicle in the Planner first.';
      notifyListeners();
      return;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _recommendations = await _service.candidates(_prefs, vehicleId);
    } on ApiException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'Recommendations could not be loaded. Try again.';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Builds the itinerary on the backend.
  ///
  /// With [auto] the backend chooses a diverse set that fits the budget.
  /// Otherwise the Traveler's own picks are priced and never dropped.
  Future<void> generate({bool auto = false}) async {
    if (_generating) return;
    final vehicleId = vehicleServerId;
    if (vehicleId == null) {
      _error = 'Choose a vehicle in the Planner first.';
      notifyListeners();
      return;
    }
    if (!auto && _selected.isEmpty) {
      _error = 'Select at least one destination before building the trip.';
      notifyListeners();
      return;
    }
    _generating = true;
    _error = null;
    notifyListeners();
    try {
      final plan = await _service.recommend(
        _prefs,
        vehicleId,
        destinationIds: auto ? null : _selected.toList(),
      );
      _itinerary = plan;
      _budget = BudgetBreakdown.fromPlan(
        plan,
        budget: _prefs.budget,
        travelers: _prefs.travelers,
        days: _prefs.days,
      );
    } on ApiException catch (error) {
      _error = error.message;
      _invalidatePlan();
    } catch (_) {
      _error = 'The itinerary could not be built. Try again.';
      _invalidatePlan();
    } finally {
      _generating = false;
      notifyListeners();
    }
  }

  /// Persists the generated plan as a backend trip.
  ///
  /// Throws [ApiException] when the server rejects it; the caller shows the
  /// message. Returns the synced trip.
  Future<Trip?> savePlan() async {
    final plan = _itinerary;
    final vehicle = _prefs.vehicle;
    if (plan == null || plan.stops.isEmpty || vehicle == null) return null;

    final app = AppStore.instance;
    final stops = <TripStop>[];
    for (final stop in plan.stops) {
      final destination = _destinationFor(app, stop.destinationId);
      if (destination == null) continue;
      stops.add(TripStop(destination: destination, order: stop.stopOrder));
    }
    if (stops.isEmpty) return null;

    final start = plan.startLat != null && plan.startLon != null
        ? Destination(
            id: 'start-location',
            name: plan.startName ?? _prefs.startName,
            category: 'Starting location',
            town: '',
            latitude: plan.startLat!,
            longitude: plan.startLon!,
          )
        : null;

    final trip = Trip(
      id: 'plan-${DateTime.now().millisecondsSinceEpoch}',
      name: _prefs.startFromCurrentLocation
          ? '${_prefs.days}-day trip'
          : '${_prefs.days}-day ${_prefs.startName} trip',
      stops: stops,
      vehicle: vehicle,
      fuelType: vehicle.fuelType,
      fuelPricePerLitre: plan.pricePerLitre ??
          app.fuelPriceFor(vehicle.fuelType).pricePerLitre,
      totalDistanceKm: plan.distanceKm,
      travelTimeMin: plan.travelTimeMin,
      predictedFuelL: plan.fuelLitres,
      expense: plan.fuelCost,
      createdAt: DateTime.now(),
      start: start,
    );
    await app.saveTrip(trip);
    // A saved trip becomes the one both tabs follow. The newest trip sits
    // first in the list, so clearing the id is enough after the server sync.
    _selectedPlanId = null;
    notifyListeners();
    return app.tripById(trip.id) ?? trip;
  }

  static Destination? _destinationFor(AppStore app, int serverId) {
    for (final destination in app.destinations) {
      if (destination.serverId == serverId) return destination;
    }
    return null;
  }

  /// Clears the draft but keeps the saved plans.
  void resetDraft({bool keepPreferences = true}) {
    _selected.clear();
    _itinerary = null;
    _budget = BudgetBreakdown.empty;
    _recommendations = const [];
    _error = null;
    if (!keepPreferences) {
      _prefs = TripPreferences.defaults();
    }
    notifyListeners();
  }
}
