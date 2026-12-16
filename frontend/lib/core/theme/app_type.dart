import 'package:flutter/material.dart';

import 'app_colors.dart';

/// oneVenture font families.
///
/// Fraunces carries display and page titles; Inter carries everything else.
abstract final class AppType {
  static const String displayFamily = 'Fraunces';
  static const String bodyFamily = 'Inter';
}

/// oneVenture type scale — light and dark travel field guide editions.
///
/// Fraunces carries display and page titles; Inter carries everything else.
/// Weights are limited to w400/w500/w600/w700 and the smallest step is 12px.
///
/// Text colors follow the ambient theme, so resolve styles through
/// [AppTextContext.text] (`context.text.body`) instead of hardcoding them.
final class AppText {
  final AppColors c;

  const AppText(this.c);

  /// Page-level title, e.g. "Discover", "Fuel Budgeting".
  TextStyle get display => TextStyle(
        fontFamily: AppType.displayFamily,
        fontSize: 32,
        height: 1.1,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.6,
        color: c.textPrimary,
      );

  /// Section heading or hero headline.
  TextStyle get title => TextStyle(
        fontFamily: AppType.displayFamily,
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: c.textPrimary,
      );

  /// Card titles, app-bar titles, dialog titles.
  TextStyle get heading => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 17,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: c.textPrimary,
      );

  /// Default body copy.
  TextStyle get body => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 14.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: c.textPrimary,
      );

  /// Emphasised body copy.
  TextStyle get bodyStrong => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 14.5,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: c.textPrimary,
      );

  /// Supporting copy under a heading.
  TextStyle get label => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 13,
        height: 1.45,
        fontWeight: FontWeight.w500,
        color: c.textSecondary,
      );

  /// Metadata: timestamps, distances, secondary stats.
  TextStyle get caption => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 12,
        height: 1.35,
        fontWeight: FontWeight.w500,
        color: c.textSecondary,
      );

  /// Small all-caps micro-labels such as "STEP 1 OF 3" or "TRIP TIMER".
  TextStyle get overline => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.9,
        color: c.textSecondary,
      );

  /// Large numeric readouts, e.g. the fuel estimate and trip timer.
  TextStyle get numeric => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 36,
        height: 1.05,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: c.textPrimary,
      );

  /// `caption` de-emphasised to the muted token, for genuinely secondary rows.
  TextStyle get captionMuted => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 12,
        height: 1.35,
        fontWeight: FontWeight.w500,
        color: c.textFaint,
      );

  TextStyle captionIn(Color color) => caption.copyWith(color: color);
  TextStyle labelIn(Color color) => label.copyWith(color: color);
  TextStyle headingIn(Color color) => heading.copyWith(color: color);
  TextStyle titleIn(Color color) => title.copyWith(color: color);
}

/// Palette-bound type styles for the closest [Theme].
extension AppTextContext on BuildContext {
  AppText get text => AppText(appColorsOf(this));
}
