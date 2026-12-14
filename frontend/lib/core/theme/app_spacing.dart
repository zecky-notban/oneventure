import 'package:flutter/widgets.dart';

/// oneVenture spacing, radius, and motion tokens.
///
/// Every layout gap should come from here so screens line up on one rhythm.
abstract final class AppSpacing {
  // Scale
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  // Screen gutters
  static const double screenH = 16;

  /// Clearance under scrollable content so the floating nav bar never covers
  /// the last row of a list.
  static const double bottomNavClearance = 116;

  /// Widest the app frame is allowed to get on a wide monitor.
  ///
  /// Below this width the layout is the same on every device. Above it the
  /// frame is centred; individual screens then use grids or two-column forms,
  /// and the phone-first screens keep a narrower reading column.
  static const double maxContentWidth = 1280;

  /// Comfortable reading width for phone-first lists (Home, Planner, Track).
  static const double readingWidth = 760;
}

/// Corner radii. Four values cover every surface in the app.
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

/// Motion durations. Two steps: quick state feedback, and page-level reveals.
abstract final class AppDuration {
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration med = Duration(milliseconds: 260);
}

/// Minimum tappable edge. Anything interactive should respect this so it clears
/// the platform accessibility guidance for touch targets.
const double kMinTouchTarget = 44;
