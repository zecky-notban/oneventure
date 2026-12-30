import 'package:flutter/material.dart';

class AppNav extends ChangeNotifier {
  AppNav._();
  static final AppNav instance = AppNav._();

  static const int home = 0;
  static const int explore = 1;
  static const int track = 2;
  static const int planner = 3;

  int index = home;

  /// Set by Explore's Navigate CTA.
  String? trackDestinationId;

  void go(int i) {
    if (i == index) return;
    index = i;
    notifyListeners();
  }

  void navigateTo(String destinationId) {
    trackDestinationId = destinationId;
    index = track;
    notifyListeners();
  }

  void clearTrackDestination() {
    trackDestinationId = null;
    notifyListeners();
  }

  /// Resets on session start/end so a new account never inherits the previous tab.
  void reset() {
    final changed = index != home || trackDestinationId != null;
    index = home;
    trackDestinationId = null;
    if (changed) notifyListeners();
  }
}
