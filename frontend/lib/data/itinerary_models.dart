/// Backend responses for the auto-itinerary recommender.
///
/// These are transport models only: the backend decides the ranking, route,
/// fuel and budget. The planner screens render these values; they never
/// recompute them.
library;

double _num(Object? value, [double fallback = 0]) =>
    (value as num?)?.toDouble() ?? fallback;

int _int(Object? value, [int fallback = 0]) =>
    (value as num?)?.toInt() ?? fallback;

String _text(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

/// One ranked destination in the picker.
class ItineraryCandidate {
  final int destinationId;
  final String name;
  final String category;
  final String town;
  final String description;
  final double latitude;
  final double longitude;
  final double rating;
  final int visitMinutes;
  final double entranceFee;
  final double mealCost;
  final double distanceKm;
  final double entranceTotal;
  final double mealTotal;
  final double fuelCost;
  final double estimatedTripCost;
  final double score;
  final String reason;

  const ItineraryCandidate({
    required this.destinationId,
    required this.name,
    required this.category,
    required this.town,
    required this.description,
    required this.latitude,
    required this.longitude,
    required this.rating,
    required this.visitMinutes,
    required this.entranceFee,
    required this.mealCost,
    required this.distanceKm,
    required this.entranceTotal,
    required this.mealTotal,
    required this.fuelCost,
    required this.estimatedTripCost,
    required this.score,
    required this.reason,
  });

  factory ItineraryCandidate.fromJson(Map<String, dynamic> json) =>
      ItineraryCandidate(
        destinationId: _int(json['destination_id']),
        name: _text(json['name']),
        category: _text(json['category']),
        town: _text(json['town']),
        description: _text(json['description']),
        latitude: _num(json['latitude']),
        longitude: _num(json['longitude']),
        rating: _num(json['rating']),
        visitMinutes: _int(json['estimated_visit_minutes'], 60),
        entranceFee: _num(json['entrance_fee_php']),
        mealCost: _num(json['avg_meal_cost_php']),
        distanceKm: _num(json['distance_km']),
        entranceTotal: _num(json['entrance_total_php']),
        mealTotal: _num(json['meal_total_php']),
        fuelCost: _num(json['fuel_cost_php']),
        estimatedTripCost: _num(json['estimated_trip_cost_php']),
        score: _num(json['score']),
        reason: _text(json['reason']),
      );
}

/// One stop in the backend's ordered itinerary.
class ItineraryStop {
  final int destinationId;
  final String name;
  final String category;
  final String town;
  final String description;
  final double latitude;
  final double longitude;
  final int stopOrder;
  final int day;
  final int visitMinutes;
  final double entranceFee;
  final double mealCost;
  final double score;

  const ItineraryStop({
    required this.destinationId,
    required this.name,
    required this.category,
    required this.town,
    required this.description,
    required this.latitude,
    required this.longitude,
    required this.stopOrder,
    required this.day,
    required this.visitMinutes,
    required this.entranceFee,
    required this.mealCost,
    required this.score,
  });

  factory ItineraryStop.fromJson(Map<String, dynamic> json) => ItineraryStop(
        destinationId: _int(json['destination_id']),
        name: _text(json['name']),
        category: _text(json['category']),
        town: _text(json['town']),
        description: _text(json['description']),
        latitude: _num(json['latitude']),
        longitude: _num(json['longitude']),
        stopOrder: _int(json['stop_order']),
        day: _int(json['day'], 1),
        visitMinutes: _int(json['estimated_visit_minutes'], 60),
        entranceFee: _num(json['entrance_fee_php']),
        mealCost: _num(json['avg_meal_cost_php']),
        score: _num(json['score']),
      );
}

/// One road leg between two points.
class ItineraryLeg {
  final String from;
  final String to;
  final double km;
  final int minutes;

  const ItineraryLeg({
    required this.from,
    required this.to,
    required this.km,
    required this.minutes,
  });

  factory ItineraryLeg.fromJson(Map<String, dynamic> json) => ItineraryLeg(
        from: _text(json['from']),
        to: _text(json['to']),
        km: _num(json['km']),
        minutes: _int(json['minutes']),
      );
}

/// Where the plan's per-litre fuel price came from.
///
/// The backend prices fuel at the cheapest gas station that sits on the planned
/// drive (LGU Admin pump prices differ by municipality) and falls back to the
/// district-wide table when no priced station is on the route. [source] is
/// `route-station` or `district-price`.
class ItineraryFuelPrice {
  final double pricePerLitre;
  final String source;
  final bool usedStation;
  final String? stationName;
  final String? stationTown;
  final double? stationDetourKm;
  final double districtPrice;
  final int stationsConsidered;
  final double? corridorMin;
  final double? corridorMax;
  final double? corridorAverage;

  const ItineraryFuelPrice({
    required this.pricePerLitre,
    required this.source,
    required this.usedStation,
    required this.districtPrice,
    this.stationName,
    this.stationTown,
    this.stationDetourKm,
    this.stationsConsidered = 0,
    this.corridorMin,
    this.corridorMax,
    this.corridorAverage,
  });

  factory ItineraryFuelPrice.fromJson(Map<String, dynamic> json) =>
      ItineraryFuelPrice(
        pricePerLitre: _num(json['price_per_liter']),
        source: _text(json['source'], 'district-price'),
        usedStation: json['used_station'] == true,
        stationName:
            json['station'] == null ? null : _text(json['station']['name']),
        stationTown:
            json['station'] == null ? null : _text(json['station']['town']),
        stationDetourKm: json['station'] == null
            ? null
            : _num(json['station']['detour_km']),
        districtPrice: _num(json['district_price_php']),
        stationsConsidered: _int(json['stations_considered']),
        corridorMin: (json['corridor_min_php'] as num?)?.toDouble(),
        corridorMax: (json['corridor_max_php'] as num?)?.toDouble(),
        corridorAverage: (json['corridor_average_php'] as num?)?.toDouble(),
      );
}

/// One day of the backend's itinerary.
class ItineraryDay {
  final int day;
  final List<ItineraryStop> stops;
  final List<ItineraryLeg> legs;
  final double distanceKm;
  final int visitMinutes;
  final bool returnsHome;
  final String? overnightTown;
  final double overnightCost;

  const ItineraryDay({
    required this.day,
    required this.stops,
    required this.legs,
    required this.distanceKm,
    required this.visitMinutes,
    required this.returnsHome,
    this.overnightTown,
    this.overnightCost = 0,
  });

  factory ItineraryDay.fromJson(Map<String, dynamic> json) => ItineraryDay(
        day: _int(json['day'], 1),
        stops: [
          for (final stop in (json['stops'] as List? ?? const []))
            ItineraryStop.fromJson(stop as Map<String, dynamic>),
        ],
        legs: [
          for (final leg in (json['legs'] as List? ?? const []))
            ItineraryLeg.fromJson(leg as Map<String, dynamic>),
        ],
        distanceKm: _num(json['distance_km']),
        visitMinutes: _int(json['visit_minutes']),
        returnsHome: json['returns_home'] == true,
        overnightTown: json['overnight_town'] as String?,
        overnightCost: _num(json['overnight_cost_php']),
      );
}

/// The complete backend plan: ordered stops, days, fuel, and budget.
class ItineraryPlan {
  final List<ItineraryStop> stops;
  final List<ItineraryDay> days;
  final List<ItineraryLeg> legs;
  final double? startLat;
  final double? startLon;
  final String? startName;
  final double distanceKm;
  final int travelTimeMin;
  final double fuelLitres;
  final double fuelCost;
  final double entranceCost;
  final double mealCost;
  final double lodgingCost;
  final double totalCost;
  final double budget;
  final double remainingBudget;
  final int travelers;
  final int? vehicleId;
  final double? pricePerLitre;

  /// Where [pricePerLitre] came from: a station on the drive or the district
  /// table. Null on older backend responses.
  final ItineraryFuelPrice? fuelPrice;

  /// How the plan itself was generated, e.g. `decision-tree plan search`.
  final String planMethod;

  /// How many stop-set/order options the fuel model priced before choosing.
  final int planOptionsEvaluated;
  final String planSelectedReason;
  final String method;
  final String? modelVersion;
  final String? fallbackReason;
  final List<String> warnings;

  const ItineraryPlan({
    required this.stops,
    required this.days,
    required this.legs,
    this.startLat,
    this.startLon,
    this.startName,
    required this.distanceKm,
    required this.travelTimeMin,
    required this.fuelLitres,
    required this.fuelCost,
    required this.entranceCost,
    required this.mealCost,
    required this.lodgingCost,
    required this.totalCost,
    required this.budget,
    required this.remainingBudget,
    required this.travelers,
    this.vehicleId,
    this.pricePerLitre,
    this.fuelPrice,
    this.planMethod = '',
    this.planOptionsEvaluated = 0,
    this.planSelectedReason = '',
    required this.method,
    this.modelVersion,
    this.fallbackReason,
    this.warnings = const [],
  });

  bool get usedFallback => fallbackReason != null;

  /// The plan was generated with the Decision Tree, not the labelled fallback.
  bool get builtWithDecisionTree => planMethod.startsWith('decision-tree');

  /// Fuel is priced at a station that actually sits on the planned drive.
  bool get pricedAtRouteStation => fuelPrice?.usedStation ?? false;

  factory ItineraryPlan.fromJson(Map<String, dynamic> json) {
    final start = json['start'] as Map<String, dynamic>?;
    final request = json['request'] as Map<String, dynamic>?;
    return ItineraryPlan(
      stops: [
        for (final stop in (json['stops'] as List? ?? const []))
          ItineraryStop.fromJson(stop as Map<String, dynamic>),
      ],
      days: [
        for (final day in (json['days'] as List? ?? const []))
          ItineraryDay.fromJson(day as Map<String, dynamic>),
      ],
      legs: [
        for (final leg in (json['legs'] as List? ?? const []))
          ItineraryLeg.fromJson(leg as Map<String, dynamic>),
      ],
      startLat: (start?['latitude'] as num?)?.toDouble(),
      startLon: (start?['longitude'] as num?)?.toDouble(),
      startName: start?['name'] as String?,
      distanceKm: _num(json['distance_km']),
      travelTimeMin: _int(json['travel_time_min']),
      fuelLitres: _num(json['predicted_fuel_l']),
      fuelCost: _num(json['fuel_cost_php']),
      entranceCost: _num(json['entrance_cost_php']),
      mealCost: _num(json['meal_cost_php']),
      lodgingCost: _num(json['lodging_cost_php']),
      totalCost: _num(json['total_cost_php']),
      budget: _num(json['budget_php']),
      remainingBudget: _num(json['remaining_budget_php']),
      travelers: _int(request?['travelers'], 1),
      vehicleId: (json['vehicle_id'] as num?)?.toInt(),
      pricePerLitre: (json['price_per_liter'] as num?)?.toDouble(),
      fuelPrice: json['fuel_price'] == null
          ? null
          : ItineraryFuelPrice.fromJson(
              json['fuel_price'] as Map<String, dynamic>,
            ),
      planMethod: _text(json['plan_method']),
      planOptionsEvaluated: _int(json['plan_options_evaluated']),
      planSelectedReason: _text(json['plan_selected_reason']),
      method: _text(json['method']),
      modelVersion: json['model_version'] as String?,
      fallbackReason: json['fallback_reason'] as String?,
      warnings: [
        for (final warning in (json['warnings'] as List? ?? const []))
          warning.toString(),
      ],
    );
  }
}
