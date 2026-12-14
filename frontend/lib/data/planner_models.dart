import 'app_store.dart';
import 'itinerary_models.dart';
import 'models.dart';

/// What the Traveler tells oneVenture before planning.
///
/// This is input only. Every decision — ranking, routing, fuel, and budget —
/// is made by the backend; the screens send these fields and render the
/// response.
class TripPreferences {
  final String startName;
  final double startLat;
  final double startLon;
  final int travelers;
  final int days;

  /// The most the Traveler will spend. Every plan cost is measured against it.
  final double budget;

  /// The bottom of the budget range. Zero means no floor is set.
  final double budgetMin;

  /// Canonical interest keys understood by the backend recommender.
  final Set<String> interests;

  /// Free-form note that the backend folds into the TF-IDF query.
  final String notes;

  /// Id of a vehicle in the Admin catalog ([Vehicle.id]).
  final String vehicleId;

  final DateTime startDate;
  final bool startFromCurrentLocation;

  const TripPreferences({
    required this.startName,
    required this.startLat,
    required this.startLon,
    this.travelers = 2,
    this.days = 2,
    this.budget = 12000,
    this.budgetMin = 0,
    this.interests = const {},
    this.notes = '',
    this.vehicleId = '',
    required this.startDate,
    this.startFromCurrentLocation = false,
  });

  /// The default plan: two travelers, two days, ₱12,000, starting in Vigan.
  factory TripPreferences.defaults() {
    final vehicles = AppStore.instance.vehicles;
    return TripPreferences(
      startName: 'Vigan City Plaza',
      startLat: 17.5747,
      startLon: 120.3869,
      budgetMin: 8000,
      vehicleId: vehicles.isEmpty ? '' : vehicles.first.id,
      startDate: DateTime.now(),
    );
  }

  /// The catalog vehicle for [vehicleId], falling back to the first synced
  /// vehicle so a stale id never leaves the planner without a vehicle.
  Vehicle? get vehicle {
    final app = AppStore.instance;
    final match = app.vehicleById(vehicleId);
    if (match != null) return match;
    final vehicles = app.vehicles;
    return vehicles.isEmpty ? null : vehicles.first;
  }

  /// Overnight stays a trip of this length needs: a 3-day trip sleeps twice.
  int get nights => days <= 1 ? 0 : days - 1;

  bool get hasBudgetRange => budgetMin > 0 && budgetMin < budget;

  TripPreferences copyWith({
    String? startName,
    double? startLat,
    double? startLon,
    int? travelers,
    int? days,
    double? budget,
    double? budgetMin,
    Set<String>? interests,
    String? notes,
    String? vehicleId,
    DateTime? startDate,
    bool? startFromCurrentLocation,
  }) {
    return TripPreferences(
      startName: startName ?? this.startName,
      startLat: startLat ?? this.startLat,
      startLon: startLon ?? this.startLon,
      travelers: travelers ?? this.travelers,
      days: days ?? this.days,
      budget: budget ?? this.budget,
      budgetMin: budgetMin ?? this.budgetMin,
      interests: interests ?? this.interests,
      notes: notes ?? this.notes,
      vehicleId: vehicleId ?? this.vehicleId,
      startDate: startDate ?? this.startDate,
      startFromCurrentLocation:
          startFromCurrentLocation ?? this.startFromCurrentLocation,
    );
  }

  /// Request body for `/itinerary/candidates` and `/itinerary/recommend`.
  Map<String, dynamic> toRequest({
    required int vehicleId,
    List<int>? destinationIds,
  }) {
    return {
      'interests': interests.toList(),
      if (notes.trim().isNotEmpty) 'notes': notes.trim(),
      'days': days,
      'travelers': travelers,
      'budget_php': budget,
      'vehicle_id': vehicleId,
      'start_lat': startLat,
      'start_lon': startLon,
      if (startName.trim().isNotEmpty) 'start_name': startName.trim(),
      if (destinationIds != null && destinationIds.isNotEmpty)
        'destination_ids': destinationIds,
    };
  }
}

/// One line of the backend's budget breakdown, prepared for display.
class BudgetLine {
  final String label;
  final double amount;
  final String? note;

  const BudgetLine({required this.label, required this.amount, this.note});
}

/// Display projection of [ItineraryPlan] costs.
///
/// This is formatting only: every figure comes from the backend response.
class BudgetBreakdown {
  final List<BudgetLine> lines;
  final double fuel;
  final double food;
  final double accommodation;
  final double entrance;
  final double total;
  final double budget;
  final int travelers;
  final int days;

  const BudgetBreakdown({
    required this.lines,
    required this.fuel,
    required this.food,
    required this.accommodation,
    required this.entrance,
    required this.total,
    required this.budget,
    required this.travelers,
    required this.days,
  });

  static const BudgetBreakdown empty = BudgetBreakdown(
    lines: [],
    fuel: 0,
    food: 0,
    accommodation: 0,
    entrance: 0,
    total: 0,
    budget: 0,
    travelers: 0,
    days: 0,
  );

  bool get isEmpty => lines.isEmpty;

  double get remaining => budget - total;

  bool get overBudget => remaining < -0.5;

  /// Share of the budget already committed, 0–1+. Zero budget reports 0.
  double get utilisation => budget <= 0 ? 0 : total / budget;

  double get perTraveler => travelers <= 0 ? total : total / travelers;

  double get perDay => days <= 0 ? total : total / days;

  factory BudgetBreakdown.fromPlan(
    ItineraryPlan plan, {
    required double budget,
    required int travelers,
    required int days,
  }) {
    final price = plan.fuelPrice;
    final priceNote = price == null
        ? 'for the whole route'
        : price.usedStation
            ? 'at ₱${price.pricePerLitre.toStringAsFixed(2)}/L · '
                '${price.stationName ?? 'a station on the route'}'
            : 'at ₱${price.pricePerLitre.toStringAsFixed(2)}/L · district price';
    final lines = <BudgetLine>[
      BudgetLine(
        label: 'Fuel',
        amount: plan.fuelCost,
        note: '${plan.fuelLitres.toStringAsFixed(2)} L $priceNote',
      ),
      if (plan.entranceCost > 0)
        BudgetLine(
          label: 'Entrance fees',
          amount: plan.entranceCost,
          note: 'For $travelers ${travelers == 1 ? 'traveler' : 'travelers'}',
        ),
      BudgetLine(
        label: 'Meals',
        amount: plan.mealCost,
        note: '$travelers ${travelers == 1 ? 'traveler' : 'travelers'} · '
            '$days ${days == 1 ? 'day' : 'days'}',
      ),
      if (plan.lodgingCost > 0)
        BudgetLine(
          label: 'Lodging',
          amount: plan.lodgingCost,
          note: '${days - 1} ${days - 1 == 1 ? 'night' : 'nights'}',
        ),
    ];
    return BudgetBreakdown(
      lines: lines,
      fuel: plan.fuelCost,
      food: plan.mealCost,
      accommodation: plan.lodgingCost,
      entrance: plan.entranceCost,
      total: plan.totalCost,
      budget: budget,
      travelers: travelers,
      days: days,
    );
  }
}

/// Canonical interest tags the backend understands.
const plannerInterests = <String, String>{
  'historical': 'Historical',
  'culture': 'Culture',
  'beach': 'Beach',
  'nature': 'Nature',
  'food': 'Food',
  'religious': 'Religious',
  'museum': 'Museum',
};
