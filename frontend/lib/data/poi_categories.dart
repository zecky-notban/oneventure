import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import 'models.dart';

/// POI categories shared by the traveler UI and the Admin review screen.
///
/// These strings must match `backend/src/categories.py` exactly: the backend
/// stores them verbatim in `destinations.category`, and the discovery endpoints
/// filter with `category = %s`. The first two are the original thesis
/// categories and stay unchanged so existing rows keep working.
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

  /// Categories a Place Owner can create. Gas stations stay with the station
  /// shell, so they are excluded here.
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

  /// Values for the shared "Category filter" dropdown used on Explore and the
  /// Admin destination manager. `All` first, then every category exactly as
  /// the backend stores it.
  static const List<String> filterValues = ['All', ...all];

  /// Maps a dropdown value to the `category=` query parameter: the category
  /// itself, or null when the Admin/traveler wants everything.
  static String? apiCategoryFor(String value) =>
      value == 'All' || value.isEmpty ? null : value;

  static bool isFood(String category) => food.contains(category);

  static bool isLodging(String category) => lodging.contains(category);

  static bool isFoodDestination(Destination destination) =>
      isFood(destination.category);

  /// A stable icon per category, used in cards and the admin queue.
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

  /// Marker colour. Food stays coral, everything else uses the app's primary.
  static Color markerColorFor(Destination destination) =>
      isFoodDestination(destination) ? AppColors.coral : AppColors.primary;
}
