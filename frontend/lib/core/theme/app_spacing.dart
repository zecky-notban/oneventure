import 'package:flutter/widgets.dart';

abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  static const double screenH = 16;

  /// Clearance so the floating nav bar never covers the last list row.
  static const double bottomNavClearance = 116;

  /// Widest the app frame gets; above this it centres while screens use grids
  /// or narrower columns.
  static const double maxContentWidth = 1280;

  static const double readingWidth = 760;
}

abstract final class AppRadius {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double pill = 999;

  static const BorderRadius allSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius allMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius allLg = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius allPill = BorderRadius.all(Radius.circular(pill));
}

abstract final class AppDuration {
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration med = Duration(milliseconds: 260);
}

/// Minimum tappable edge to clear platform touch-target guidance.
const double kMinTouchTarget = 44;
