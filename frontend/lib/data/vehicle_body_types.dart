import 'models.dart';

/// Shared body-type taxonomy so Admin and traveler pickers narrow the catalog the same way.
abstract final class VehicleBodyTypes {
  /// Chip label and stored slug; `All` first.
  static const entries = <(String, String)>[
    ('All', ''),
    ('Motorcycle', 'motorcycle'),
    ('Sedan', 'sedan'),
    ('SUV', 'suv'),
    ('MPV', 'mpv'),
    ('Van', 'van'),
    ('Pickup', 'pickup'),
  ];

  static String slugFor(String label) =>
      entries.firstWhere((entry) => entry.$1 == label).$2;

  /// Matches stored slug, falling back to display name for pre-`vehicleType` rows.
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

  static bool matchesQuery(Vehicle vehicle, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return vehicle.type.toLowerCase().contains(q) ||
        vehicle.fuelType.label.toLowerCase().contains(q) ||
        vehicle.vehicleType.toLowerCase().contains(q);
  }
}
