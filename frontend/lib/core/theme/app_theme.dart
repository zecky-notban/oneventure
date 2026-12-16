import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_type.dart';

/// Light edition of the oneVenture theme.
ThemeData buildLightTheme() => buildAppTheme(const AppColors.light());

/// Dark edition of the oneVenture theme.
ThemeData buildDarkTheme() => buildAppTheme(const AppColors.dark());

/// Builds the oneVenture theme for [palette].
///
/// Both editions are built from the same recipe so the two stay visually
/// identical apart from the palette: every role comes from [AppColors], and
/// the palette itself rides on the ThemeData as a [ThemeExtension] that
/// screens read back with `context.appColors`.
ThemeData buildAppTheme(AppColors palette) {
  final isDark = palette.background.computeLuminance() < 0.5;
  final scheme = ColorScheme(
    brightness: isDark ? Brightness.dark : Brightness.light,
    primary: palette.primary,
    onPrimary: palette.onPrimary,
    secondary: palette.coral,
    onSecondary: isDark ? palette.onPrimary : Colors.white,
    surface: palette.surface,
    onSurface: palette.textPrimary,
    onSurfaceVariant: palette.textSecondary,
    outline: palette.surfaceBorder,
    outlineVariant: palette.surfaceBorder,
    error: palette.coral,
    onError: isDark ? palette.onPrimary : Colors.white,
    surfaceContainerHighest: palette.surfaceAlt,
    surfaceContainerHigh: palette.surfaceAlt,
    surfaceContainer: palette.surfaceAlt,
  );

  final inputBorder = OutlineInputBorder(
    borderRadius: AppRadius.allMd,
    borderSide: BorderSide(color: palette.surfaceBorder),
  );
  final inputBorderFocused = OutlineInputBorder(
    borderRadius: AppRadius.allMd,
    borderSide: BorderSide(color: palette.primary, width: 1.6),
  );
  final errorBorder = OutlineInputBorder(
    borderRadius: AppRadius.allMd,
    borderSide: BorderSide(color: palette.coral),
  );

  final text = AppText(palette);

  return ThemeData(
    useMaterial3: true,
    brightness: isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    fontFamily: AppType.bodyFamily,
    splashFactory: InkRipple.splashFactory,
    visualDensity: VisualDensity.standard,
    extensions: [palette],
    textTheme: TextTheme(
      displayLarge: text.display,
      displayMedium: text.display,
      headlineLarge: text.title,
      headlineMedium: text.title,
      titleLarge: text.heading,
      titleMedium: text.heading,
      bodyLarge: text.body,
      bodyMedium: text.body,
      bodySmall: text.caption,
      labelLarge: text.bodyStrong,
      labelMedium: text.label,
      labelSmall: text.caption,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.heading,
      iconTheme: IconThemeData(color: palette.textPrimary),
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.allLg),
    ),
    dividerTheme: DividerThemeData(
      color: palette.surfaceBorder,
      thickness: 1,
      space: 1,
    ),
    iconTheme: IconThemeData(color: palette.textSecondary, size: 20),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surface,
      hintStyle: TextStyle(
        fontFamily: AppType.bodyFamily,
        color: palette.textFaint,
        fontSize: 14,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorderFocused,
      errorBorder: errorBorder,
      focusedErrorBorder: errorBorder.copyWith(
        borderSide: BorderSide(color: palette.coral, width: 1.6),
      ),
      prefixIconColor: palette.textFaint,
      suffixIconColor: palette.textFaint,
      labelStyle: text.label,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: palette.primary,
        foregroundColor: palette.onPrimary,
        disabledBackgroundColor: palette.surfaceAlt,
        disabledForegroundColor: palette.textFaint,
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
        foregroundColor: palette.primary,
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
        foregroundColor: palette.textSecondary,
        minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.surface,
      selectedColor: palette.surfaceAlt,
      side: BorderSide(color: palette.surfaceBorder),
      labelStyle: TextStyle(
        fontFamily: AppType.bodyFamily,
        color: palette.textSecondary,
        fontSize: 13,
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.primary,
      linearTrackColor: palette.surfaceAlt,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.textPrimary,
      contentTextStyle: TextStyle(
        fontFamily: AppType.bodyFamily,
        color: palette.background,
        fontSize: 14,
      ),
      behavior: SnackBarBehavior.floating,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.allMd),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: palette.textPrimary,
        borderRadius: AppRadius.allSm,
      ),
      textStyle: TextStyle(
        fontFamily: AppType.bodyFamily,
        color: palette.background,
        fontSize: 12,
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: palette.surface,
      indicatorColor: palette.primary,
      selectedIconTheme: IconThemeData(color: palette.onPrimary),
      unselectedIconTheme: IconThemeData(color: palette.textFaint),
      selectedLabelTextStyle: TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: palette.primary,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontFamily: AppType.bodyFamily,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: palette.textFaint,
      ),
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        // Touch platforms get their platform-native feel; desktop and web
        // share the quick fade, which reads better in a resizable window.
        TargetPlatform.android: const FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: const CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: const FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: const FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: const FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.fuchsia: const FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}
