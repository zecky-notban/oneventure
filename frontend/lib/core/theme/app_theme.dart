import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_type.dart';

/// Builds the global light theme used by every oneVenture screen.
ThemeData buildAppTheme() {
  const scheme = ColorScheme.light(
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    secondary: AppColors.coral,
    onSecondary: Colors.white,
    surface: AppColors.surface,
    onSurface: AppColors.textPrimary,
    onSurfaceVariant: AppColors.textSecondary,
    outline: AppColors.surfaceBorder,
    error: AppColors.coral,
    onError: Colors.white,
  );

  final inputBorder = OutlineInputBorder(
    borderRadius: AppRadius.allMd,
    borderSide: const BorderSide(color: AppColors.surfaceBorder),
  );
  final inputBorderFocused = OutlineInputBorder(
    borderRadius: AppRadius.allMd,
    borderSide: const BorderSide(color: AppColors.primary, width: 1.6),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    fontFamily: AppType.bodyFamily,
    splashFactory: InkRipple.splashFactory,
    visualDensity: VisualDensity.standard,
    textTheme: const TextTheme(
      displayLarge: AppType.display,
      displayMedium: AppType.display,
      headlineLarge: AppType.title,
      headlineMedium: AppType.title,
      titleLarge: AppType.heading,
      titleMedium: AppType.heading,
      bodyLarge: AppType.body,
      bodyMedium: AppType.body,
      bodySmall: AppType.caption,
      labelLarge: AppType.bodyStrong,
      labelMedium: AppType.label,
      labelSmall: AppType.caption,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: AppType.heading,
      iconTheme: IconThemeData(color: AppColors.textPrimary),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.allLg),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.surfaceBorder,
      thickness: 1,
      space: 1,
    ),
    iconTheme: const IconThemeData(color: AppColors.textSecondary, size: 20),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      hintStyle: const TextStyle(
        fontFamily: AppType.bodyFamily,
        color: AppColors.textFaint,
        fontSize: 14,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorderFocused,
      errorBorder: OutlineInputBorder(
        borderRadius: AppRadius.allMd,
        borderSide: const BorderSide(color: AppColors.coral),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: AppRadius.allMd,
        borderSide: const BorderSide(color: AppColors.coral, width: 1.6),
      ),
      prefixIconColor: AppColors.textFaint,
      suffixIconColor: AppColors.textFaint,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        disabledBackgroundColor: AppColors.surfaceAlt,
        disabledForegroundColor: AppColors.textFaint,
        elevation: 0,
        minimumSize: const Size.fromHeight(kMinTouchTarget),
        textStyle: const TextStyle(
          fontFamily: AppType.bodyFamily,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        minimumSize: const Size(0, kMinTouchTarget),
        textStyle: const TextStyle(
          fontFamily: AppType.bodyFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: AppColors.textSecondary,
        minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
      ),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: AppColors.surface,
      selectedColor: AppColors.surfaceAlt,
      side: BorderSide(color: AppColors.surfaceBorder),
      labelStyle: TextStyle(
        fontFamily: AppType.bodyFamily,
        color: AppColors.textSecondary,
        fontSize: 13,
      ),
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.primary,
      linearTrackColor: AppColors.surfaceAlt,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.textPrimary,
      contentTextStyle: const TextStyle(
        fontFamily: AppType.bodyFamily,
        color: AppColors.onPrimary,
        fontSize: 14,
      ),
      behavior: SnackBarBehavior.floating,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.textPrimary,
        borderRadius: AppRadius.allSm,
      ),
      textStyle: TextStyle(
        fontFamily: AppType.bodyFamily,
        color: AppColors.onPrimary,
        fontSize: 12,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
