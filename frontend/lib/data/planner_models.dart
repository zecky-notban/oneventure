import 'app_store.dart';
import 'itinerary_models.dart';
import 'models.dart';

/// Planner input only; all ranking, routing, fuel, and budget decisions happen on the backend.
class TripPreferences {
  final String startName;
  final double startLat;
  final double startLon;
  final int travelers;
  final int days;

  final double budget;

  /// Lower bound when > 0; zero means no floor.
  final double budgetMin;

  final Set<String> interests;

  /// Free-form note folded into the backend's TF-IDF query.
  final String notes;

  /// Admin catalog [Vehicle.id].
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

  /// Catalog vehicle for [vehicleId], falling back to the first so a stale id never leaves no vehicle.
  Vehicle? get vehicle {
    final app = AppStore.instance;
    final match = app.vehicleById(vehicleId);
    if (match != null) return match;
    final vehicles = app.vehicles;
    return vehicles.isEmpty ? null : vehicles.first;
  }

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

class BudgetLine {
  final String label;
  final double amount;
  final String? note;

  const BudgetLine({required this.label, required this.amount, this.note});
}

/// Formats [ItineraryPlan] costs; every figure comes from the backend response.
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

  /// Fraction of budget committed; zero budget reports 0.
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

const plannerInterests = <String, String>{
  'historical': 'Historical',
  'culture': 'Culture',
  'beach': 'Beach',
  'nature': 'Nature',
  'food': 'Food',
  'religious': 'Religious',
  'museum': 'Museum',
};
