import 'package:flutter/material.dart';

import 'models.dart';

/// Must match `backend/src/categories.py` exactly; the first two are legacy
/// thesis categories kept unchanged so existing rows keep working.
abstract final class PoiCategories {
  static const String touristDestination = 'Tourist Destination';
  static const String touristAttraction = 'Tourist Attraction';
  static const String historicalLandmark = 'Historical Landmark';
  static const String religiousSite = 'Church / Religious Site';
  static const String restaurant = 'Restaurant';
  static const String cafe = 'Cafe';
  static const String hotel = 'Hotel / Accommodation';
  static const String transient = 'Transient / Lodging';
  static const String park = 'Park / Recreation';
  static const String gasStation = 'Gas Station';
  static const String other = 'Other';

  static const List<String> all = [
    touristDestination,
    touristAttraction,
    historicalLandmark,
    religiousSite,
    restaurant,
    cafe,
    hotel,
    transient,
    park,
    gasStation,
    other,
  ];

  static const List<String> food = [restaurant, cafe];

  /// Categories that publish room/rate options instead of a menu.
  static const List<String> lodging = [hotel, transient];

  /// Place Owner categories; gas stations stay with the station shell.
  static const List<String> placeOwner = [
    touristDestination,
    touristAttraction,
    historicalLandmark,
    religiousSite,
    restaurant,
    cafe,
    hotel,
    transient,
    park,
    other,
  ];

  /// Dropdown values: `All` then every backend category verbatim.
  static const List<String> filterValues = ['All', ...all];

  static String? apiCategoryFor(String value) =>
      value == 'All' || value.isEmpty ? null : value;

  static bool isFood(String category) => food.contains(category);

  static bool isLodging(String category) => lodging.contains(category);

  static bool isFoodDestination(Destination destination) =>
      isFood(destination.category);

  static IconData iconFor(String category) => switch (category) {
        touristAttraction => Icons.attractions_rounded,
        historicalLandmark => Icons.account_balance_rounded,
        religiousSite => Icons.church_rounded,
        restaurant => Icons.restaurant_rounded,
        cafe => Icons.local_cafe_rounded,
        hotel => Icons.hotel_rounded,
        transient => Icons.bedroom_parent_rounded,
        park => Icons.park_rounded,
        gasStation => Icons.local_gas_station_rounded,
        _ => Icons.place_rounded,
      };
}
