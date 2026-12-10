import 'dart:math' as math;

import '../../data/models.dart';

/// Pure trip-estimate helpers.
///
/// The thesis estimates fuel from travel distance and the selected vehicle's
/// rated efficiency, then multiplies by the current price of the selected fuel.
/// Keeping this side-effect free makes it testable and keeps a clearly labelled
/// formula fallback while the backend's Decision Tree artifact is unavailable.
abstract final class TripEstimator {
  /// Average district driving speed used for the travel-time estimate.
  static const double averageSpeedKmh = 40;

  /// Great-circle distance between two destinations, in kilometres.
  static double distanceKm(Destination a, Destination b) {
    const earthRadiusKm = 6371.0088;
    final lat1 = _radians(a.latitude);
    final lat2 = _radians(b.latitude);
    final dLat = lat2 - lat1;
    final dLon = _radians(b.longitude - a.longitude);
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) * math.cos(lat2) *
            math.sin(dLon / 2) * math.sin(dLon / 2);
    return 2 * earthRadiusKm * math.asin(math.min(1, math.sqrt(h)));
  }

  /// Orders stops with a nearest-neighbour heuristic.
  ///
  /// With a [start] point, the first stop is the one nearest to it — the trip
  /// begins where the Traveler actually is — and every following stop is the
  /// nearest unvisited one from the stop before it. Without a start, the first
  /// selected destination stays the anchor so the route the Traveler built
  /// stays recognisable while the remaining stops are shortened.
  static List<Destination> optimize(List<Destination> stops, {Destination? start}) {
    if (stops.length <= 2) return List<Destination>.of(stops);

    final remaining = List<Destination>.of(stops);
    final ordered = <Destination>[];
    if (start != null) {
      var nearestIndex = 0;
      var nearestDistance = double.infinity;
      for (var i = 0; i < remaining.length; i++) {
        final d = distanceKm(start, remaining[i]);
        if (d < nearestDistance) {
          nearestDistance = d;
          nearestIndex = i;
        }
      }
      ordered.add(remaining.removeAt(nearestIndex));
    } else {
      ordered.add(remaining.removeAt(0));
    }

    while (remaining.isNotEmpty) {
      final last = ordered.last;
      var bestIndex = 0;
      var bestDistance = double.infinity;
      for (var i = 0; i < remaining.length; i++) {
        final d = distanceKm(last, remaining[i]);
        if (d < bestDistance) {
          bestDistance = d;
          bestIndex = i;
        }
      }
      ordered.add(remaining.removeAt(bestIndex));
    }
    return ordered;
  }

  /// Builds the complete estimate for a set of selected destinations.
  ///
  /// The distance is the sum of every leg: start→first stop (when [start] is
  /// provided), then each stop to the next — A→B plus B→C — so the fuel and
  /// expense cover the whole itinerary, never a single hop.
  static TripEstimate estimate({
    required List<Destination> stops,
    required Vehicle vehicle,
    required FuelPrice fuelPrice,
    bool optimizeRoute = true,
    Destination? start,
  }) {
    final ordered =
        optimizeRoute ? optimize(stops, start: start) : List<Destination>.of(stops);
    var distance = 0.0;
    if (start != null && ordered.isNotEmpty) {
      distance += distanceKm(start, ordered.first);
    }
    for (var i = 1; i < ordered.length; i++) {
      distance += distanceKm(ordered[i - 1], ordered[i]);
    }

    final litres = distance / vehicle.ratedKmPerLitre;
    final expense = litres * fuelPrice.pricePerLitre;
    final travelTimeMin = distance <= 0
        ? 0
        : math.max(1, (distance / averageSpeedKmh * 60).round());

    return TripEstimate(
      stops: [
        for (var i = 0; i < ordered.length; i++)
          TripStop(destination: ordered[i], order: i + 1),
      ],
      distanceKm: distance,
      travelTimeMin: travelTimeMin,
      litres: litres,
      expense: expense,
    );
  }

  /// Consumption per kilometre (L/km) for the selected vehicle.
  static double litresPerKm(double ratedKmPerLitre) {
    if (ratedKmPerLitre <= 0) return 0;
    return 1 / ratedKmPerLitre;
  }

  static double _radians(double degrees) => degrees * math.pi / 180;

  static String peso(num amount) {
    final rounded = amount.round();
    final digits = rounded.abs().toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (match) => ',',
        );
    return '₱${rounded < 0 ? '-' : ''}$digits';
  }

  static String litres(double value) => '${value.toStringAsFixed(2)} L';

  static String distance(double value) => '${value.toStringAsFixed(1)} km';

  static String duration(int minutes) {
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours h' : '$hours h $rest min';
  }
}
