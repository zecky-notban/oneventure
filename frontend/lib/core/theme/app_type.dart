import 'package:flutter/material.dart';

import 'app_colors.dart';

/// oneVenture type scale — light travel field guide.
///
/// Fraunces carries display and page titles; Inter carries everything else.
/// Weights are limited to w400/w500/w600/w700 and the smallest step is 12px.
abstract final class AppType {
  static const String displayFamily = 'Fraunces';
  static const String bodyFamily = 'Inter';

  /// Page-level title, e.g. "Discover", "Fuel Budgeting".
  static const TextStyle display = TextStyle(
    fontFamily: displayFamily,
    fontSize: 32,
    height: 1.1,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.6,
    color: AppColors.textPrimary,
  );

  /// Section heading or hero headline.
  static const TextStyle title = TextStyle(
    fontFamily: displayFamily,
    fontSize: 22,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: AppColors.textPrimary,
  );

  /// Card titles, app-bar titles, dialog titles.
  static const TextStyle heading = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 17,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  /// Default body copy.
  static const TextStyle body = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 14.5,
    height: 1.5,
    fontWeight: FontWeight.w400,
    color: AppColors.textPrimary,
  );

  /// Emphasised body copy.
  static const TextStyle bodyStrong = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 14.5,
    height: 1.4,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  /// Supporting copy under a heading.
  static const TextStyle label = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 13,
    height: 1.45,
    fontWeight: FontWeight.w500,
    color: AppColors.textSecondary,
  );

  /// Metadata: timestamps, distances, secondary stats.
  static const TextStyle caption = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: AppColors.textSecondary,
  );

  /// Small all-caps micro-labels such as "STEP 1 OF 3" or "TRIP TIMER".
  static const TextStyle overline = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 11,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.9,
    color: AppColors.textSecondary,
  );

  /// Large numeric readouts, e.g. the fuel estimate and trip timer.
  static const TextStyle numeric = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 36,
    height: 1.05,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    color: AppColors.textPrimary,
  );

  /// `caption` de-emphasised to the muted token, for genuinely secondary rows.
  static const TextStyle captionMuted = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: AppColors.textFaint,
  );

  static TextStyle captionIn(Color color) => caption.copyWith(color: color);
  static TextStyle labelIn(Color color) => label.copyWith(color: color);
  static TextStyle headingIn(Color color) => heading.copyWith(color: color);
  static TextStyle titleIn(Color color) => title.copyWith(color: color);
}
