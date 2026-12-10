import 'package:flutter/material.dart';

/// Shared tab controller so any screen can switch bottom-nav tabs.
///
/// Tab order: 0 Home · 1 Explore · 2 Track · 3 Planner (recommender + trips).
class AppNav extends ChangeNotifier {
  AppNav._();
  static final AppNav instance = AppNav._();

  /// Bottom-nav positions, in the order the nav bar shows them.
  static const int home = 0;
  static const int explore = 1;
  static const int track = 2;
  static const int planner = 3;

  int index = home;

  /// Destination the Track tab should focus on, set by Explore's Navigate CTA.
  String? trackDestinationId;

  void go(int i) {
    if (i == index) return;
    index = i;
    notifyListeners();
  }

  /// Opens Track with a specific destination selected.
  void navigateTo(String destinationId) {
    trackDestinationId = destinationId;
    index = track;
    notifyListeners();
  }

  void clearTrackDestination() {
    trackDestinationId = null;
    notifyListeners();
  }

  /// Returns the app to a clean Home tab. Called when a session starts or ends
  /// so a new account never inherits the previous account's tab.
  void reset() {
    final changed = index != home || trackDestinationId != null;
    index = home;
    trackDestinationId = null;
    if (changed) notifyListeners();
  }
}
