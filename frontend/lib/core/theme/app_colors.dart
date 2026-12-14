import 'package:flutter/material.dart';

/// oneVenture design-system palette — light pink travel field guide.
///
/// Soft rose-paper surfaces, a deep pink as the single interactive colour, and
/// a warm coral-orange reserved for live GPS and destructive confirmation.
/// Amber and green stay semantic: heritage/ratings and completion.
abstract final class AppColors {
  // Canvas and surfaces
  static const Color background = Color(0xFFFDF1F5);
  static const Color surface = Color(0xFFFFF9FB);
  static const Color surfaceAlt = Color(0xFFF9E7EE);
  static const Color surfaceBorder = Color(0xFFEFD6DF);

  // Primary — rose pink. Kept dark enough to be legible as text on the light
  // surfaces as well as a button fill (5.2:1 against onPrimary).
  static const Color primary = Color(0xFFC42A61);
  static const Color primarySoft = Color(0xFFE0618F);
  static const Color primaryDeep = Color(0xFFA61E4D);
  static const Color onPrimary = Color(0xFFFFF7FA);

  // Semantic accents. All three clear the 4.5:1 floor for small text on the
  // paper background, because they are used as badge labels, not just fills.
  static const Color coral = Color(0xFFBC4306);
  static const Color coralDeep = Color(0xFF9E3604);
  static const Color amber = Color(0xFF9A6412);
  static const Color green = Color(0xFF2F7D5B);

  // Text
  static const Color textPrimary = Color(0xFF2E1A24);
  static const Color textSecondary = Color(0xFF5A4350);
  static const Color textFaint = Color(0xFF755B68);

  /// Visible keyboard-focus ring, drawn on top of tinted surfaces.
  static const Color focusRing = Color(0xFFE0618F);

  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryDeep, primary],
  );

  static const LinearGradient coralGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [coralDeep, coral],
  );

  // Elevation
  static const List<BoxShadow> shadowLow = [
    BoxShadow(color: Color(0x142E1020), blurRadius: 10, offset: Offset(0, 3)),
  ];

  static const List<BoxShadow> shadowHigh = [
    BoxShadow(color: Color(0x242E1020), blurRadius: 26, offset: Offset(0, 10)),
  ];

  /// Soft lift under primary actions.
  static const List<BoxShadow> accentGlow = [
    BoxShadow(color: Color(0x33C42A61), blurRadius: 18, offset: Offset(0, 6)),
  ];

  /// Standard hairline for cards and inputs sitting on [surface].
  static const Color cardBorder = Color(0xFFF0DBE2);

  // Compatibility aliases for code that still speaks in the old cyan tokens.
  // New work should use the semantic names above.
  static const Color cyan = primary;
  static const Color cyanSoft = primarySoft;
  static const Color cyanDeep = primaryDeep;
  static const Color onCyan = onPrimary;
  static const LinearGradient cyanGradient = primaryGradient;
  static const List<BoxShadow> accentGlowCoral = accentGlow;
}
