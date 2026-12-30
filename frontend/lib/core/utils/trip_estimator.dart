import 'dart:math' as math;

import '../../data/models.dart';

/// Side-effect free trip helpers with a formula fallback while the backend's
/// Decision Tree artifact is unavailable.
abstract final class TripEstimator {
  static const double averageSpeedKmh = 40;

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

  /// Nearest-neighbour ordering; [start] anchors near the traveler, otherwise
  /// the first selected stop stays fixed so the chosen route stays recognisable.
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

  /// Sums every leg — start→first stop and each stop to the next — so fuel and
  /// expense cover the whole itinerary.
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
