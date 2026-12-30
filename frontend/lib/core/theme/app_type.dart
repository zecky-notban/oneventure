import 'package:flutter/material.dart';

import 'app_colors.dart';

abstract final class AppType {
  static const String displayFamily = 'Fraunces';
  static const String bodyFamily = 'Inter';
}

/// Resolve styles through [AppTextContext.text] so colors follow the theme.
final class AppText {
  final AppColors c;

  const AppText(this.c);

  TextStyle get display => TextStyle(
        fontFamily: AppType.displayFamily,
        fontSize: 32,
        height: 1.1,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.6,
        color: c.textPrimary,
      );

  TextStyle get title => TextStyle(
        fontFamily: AppType.displayFamily,
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: c.textPrimary,
      );

  TextStyle get heading => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 17,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: c.textPrimary,
      );

  TextStyle get body => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 14.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: c.textPrimary,
      );

  TextStyle get bodyStrong => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 14.5,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: c.textPrimary,
      );

  TextStyle get label => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 13,
        height: 1.45,
        fontWeight: FontWeight.w500,
        color: c.textSecondary,
      );

  TextStyle get caption => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 12,
        height: 1.35,
        fontWeight: FontWeight.w500,
        color: c.textSecondary,
      );

  TextStyle get overline => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.9,
        color: c.textSecondary,
      );

  TextStyle get numeric => TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 36,
        height: 1.05,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: c.textPrimary,
      );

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

extension AppTextContext on BuildContext {
  AppText get text => AppText(appColorsOf(this));
}
