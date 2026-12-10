import '../core/utils/trip_estimator.dart';
import 'models.dart';

/// One fuel estimate, shared by Itinerary Planning and Trip Tracking.
///
/// Built either from the backend's `/predict` / `/estimate` response (the
/// authoritative numbers) or, when the backend is unreachable, from the same
/// formula locally: distance / efficiency x price per liter.
///
/// The backend is authoritative: it returns either the Decision Tree
/// prediction or the labelled formula fallback. The local formula is only a
/// clearly labelled fallback, never a second predictive model. The Decision
/// Tree seam lives in `src/services/fuel_estimation.py`.
class FuelEstimate {
  /// Route length the estimate covers, in kilometres.
  final double distanceKm;

  /// Driving-time estimate in minutes, when the backend supplies one.
  final int travelTimeMin;

  /// Estimated consumption in litres.
  final double liters;

  /// Estimated cost in Philippine pesos.
  final double cost;

  /// Consumption per kilometre for the selected vehicle (L/km).
  final double litersPerKm;

  /// Current fuel price used (PHP per litre).
  final double pricePerLiter;

  /// Vehicle efficiency used (km/L).
  final double efficiencyKmPerL;

  /// Display label of the fuel type, e.g. `Gasoline`.
  final String fuelTypeLabel;

  /// Display label of the vehicle the estimate is for.
  final String vehicleLabel;

  /// Backend method label, e.g. `decision_tree` or
  /// `formula-based (distance / rated efficiency)`.
  final String method;

  /// True when the numbers came from the backend rather than the local copy
  /// of the formula. The flag only records provenance; the backend decides
  /// which method produced the figures.
  final bool fromBackend;

  const FuelEstimate({
    required this.distanceKm,
    required this.travelTimeMin,
    required this.liters,
    required this.cost,
    required this.litersPerKm,
    required this.pricePerLiter,
    required this.efficiencyKmPerL,
    required this.fuelTypeLabel,
    required this.vehicleLabel,
    required this.method,
    required this.fromBackend,
  });

  /// Parses a `POST /predict` response.
  factory FuelEstimate.fromPredict(Map<String, dynamic> json) => FuelEstimate(
        distanceKm: (json['distance_km'] as num).toDouble(),
        travelTimeMin: 0,
        liters: (json['predicted_fuel_l'] as num).toDouble(),
        cost: (json['trip_expense'] as num).toDouble(),
        litersPerKm: (json['liters_per_km'] as num).toDouble(),
        pricePerLiter: (json['price_per_liter'] as num).toDouble(),
        efficiencyKmPerL: (json['rated_efficiency'] as num).toDouble(),
        fuelTypeLabel: _fuelLabel(json['fuel_type'] as String?),
        vehicleLabel: (json['vehicle_name'] as String?) ??
            _vehicleLabel(json['vehicle_type'] as String?),
        method: (json['method'] as String?) ?? _formulaMethodLabel,
        fromBackend: true,
      );

  /// Parses a `POST /estimate` response (itinerary route).
  factory FuelEstimate.fromRouteEstimate(Map<String, dynamic> json) =>
      FuelEstimate(
        distanceKm: (json['distance_km'] as num).toDouble(),
        travelTimeMin: (json['travel_time_min'] as num?)?.toInt() ?? 0,
        liters: (json['predicted_fuel_l'] as num).toDouble(),
        cost: (json['trip_expense'] as num).toDouble(),
        litersPerKm: (json['liters_per_km'] as num).toDouble(),
        pricePerLiter: (json['price_per_liter'] as num).toDouble(),
        efficiencyKmPerL: (json['rated_efficiency'] as num).toDouble(),
        fuelTypeLabel: _fuelLabel(json['fuel_type'] as String?),
        vehicleLabel: (json['vehicle_name'] as String?) ??
            _vehicleLabel(json['vehicle_type'] as String?),
        method: (json['method'] as String?) ?? _formulaMethodLabel,
        fromBackend: true,
      );

  /// Local fallback that mirrors the backend formula exactly.
  ///
  /// Used when the device is offline. [travelTimeMin] may be supplied when the
  /// caller already computed it; otherwise it is derived from the distance.
  factory FuelEstimate.formula({
    required double distanceKm,
    required Vehicle vehicle,
    required FuelPrice fuelPrice,
    int? travelTimeMin,
    bool fromBackend = false,
  }) {
    final liters = distanceKm / vehicle.ratedKmPerLitre;
    return FuelEstimate(
      distanceKm: distanceKm,
      travelTimeMin: travelTimeMin ??
          (distanceKm <= 0
              ? 0
              : (distanceKm / TripEstimator.averageSpeedKmh * 60).round()),
      liters: liters,
      cost: liters * fuelPrice.pricePerLitre,
      litersPerKm: 1 / vehicle.ratedKmPerLitre,
      pricePerLiter: fuelPrice.pricePerLitre,
      efficiencyKmPerL: vehicle.ratedKmPerLitre,
      fuelTypeLabel: vehicle.fuelType.label,
      vehicleLabel: vehicle.type,
      method: _formulaMethodLabel,
      fromBackend: fromBackend,
    );
  }

  static const String _formulaMethodLabel =
      'formula-based (distance / rated efficiency)';

  static String _fuelLabel(String? slug) => switch (slug) {
        'diesel' => 'Diesel',
        _ => 'Gasoline',
      };

  static String _vehicleLabel(String? slug) => switch (slug) {
        'motorcycle' => 'Motorcycle',
        'suv' => 'SUV',
        'mpv' => 'MPV',
        'pickup' => 'Pickup',
        'van' => 'Van',
        'sedan' => 'Sedan / Car',
        _ => slug ?? 'Vehicle',
      };
}
