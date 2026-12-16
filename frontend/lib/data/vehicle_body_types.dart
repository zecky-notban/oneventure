import 'models.dart';

/// Vehicle body-type taxonomy shared by the Admin vehicle manager and the
/// traveler's Plan-a-trip vehicle picker, so both narrow the catalog the
/// same way.
abstract final class VehicleBodyTypes {
  /// Chip label and the thesis body-type slug it keeps. `All` first.
  static const entries = <(String, String)>[
    ('All', ''),
    ('Motorcycle', 'motorcycle'),
    ('Sedan', 'sedan'),
    ('SUV', 'suv'),
    ('MPV', 'mpv'),
    ('Van', 'van'),
    ('Pickup', 'pickup'),
  ];

  /// The slug a chip label keeps, e.g. `'Sedan' -> 'sedan'`.
  static String slugFor(String label) =>
      entries.firstWhere((entry) => entry.$1 == label).$2;

  /// Matches the stored body-type slug, falling back to the display name for
  /// rows created before `vehicleType` was filled in.
  static bool matches(Vehicle vehicle, String slug) {
    if (slug.isEmpty) return true;
    if (vehicle.vehicleType.isNotEmpty) return vehicle.vehicleType == slug;
    final name = vehicle.type.toLowerCase();
    return switch (slug) {
      'motorcycle' => name.contains('motor'),
      'sedan' => name.contains('sedan') || name.contains('car'),
      _ => name.contains(slug),
    };
  }

  /// Keyword match across the display name, fuel label, and body-type slug —
  /// the search the Admin's vehicle manager offers.
  static bool matchesQuery(Vehicle vehicle, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return vehicle.type.toLowerCase().contains(q) ||
        vehicle.fuelType.label.toLowerCase().contains(q) ||
        vehicle.vehicleType.toLowerCase().contains(q);
  }
}
