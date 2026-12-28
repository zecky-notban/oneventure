import 'package:flutter/material.dart';

/// oneVenture design-system palette — a rose "travel field guide" that ships
/// in two editions: the light paper edition and the dark plum edition.
///
/// [AppColors] is a [ThemeExtension] resolved from the ambient [Theme], so
/// every screen automatically follows the active theme mode. Resolve it with
/// [appColorsOf] (or the `context.appColors` getter):
///
/// ```dart
/// final palette = context.appColors;
/// Container(color: palette.surface)
/// ```
///
/// Never hardcode a color: if a value is missing, add it here in BOTH the
/// light and dark constructors so the two editions stay in lockstep.
///
/// Semantics of the identity, unchanged from the original light palette:
/// soft rose-paper surfaces, a deep pink as the single interactive colour,
/// and a warm coral reserved for live GPS and destructive confirmation.
/// Amber and green stay semantic: heritage/ratings and completion.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.surfaceBorder,
    required this.primary,
    required this.primarySoft,
    required this.primaryDeep,
    required this.onPrimary,
    required this.coral,
    required this.coralDeep,
    required this.amber,
    required this.green,
    required this.textPrimary,
    required this.textSecondary,
    required this.textFaint,
    required this.focusRing,
    required this.primaryGradient,
    required this.coralGradient,
    required this.shadowLow,
    required this.shadowHigh,
    required this.accentGlow,
    required this.cardBorder,
  });

   /// Light edition: the logo's blue on cool white surfaces.
  const AppColors.light()
      : this(
          background: const Color(0xFFF5F8FF),
          surface: const Color(0xFFFFFFFF),
          surfaceAlt: const Color(0xFFE9EFFC),
          surfaceBorder: const Color(0xFFD5DFF5),
          primary: const Color(0xFF2456D6),
          primarySoft: const Color(0xFF4A7BEA),
          primaryDeep: const Color(0xFF1F3A8A),
          onPrimary: const Color(0xFFFFFFFF),
          coral: const Color(0xFFBC4306),
          coralDeep: const Color(0xFF9E3604),
          amber: const Color(0xFF9A6412),
          green: const Color(0xFF2F7D5B),
          textPrimary: const Color(0xFF14213D),
          textSecondary: const Color(0xFF3F4C6B),
          textFaint: const Color(0xFF5B6785),
          focusRing: const Color(0xFF1482C5),
          primaryGradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1F3A8A), Color(0xFF2456D6)],
          ),
          coralGradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF9E3604), Color(0xFFBC4306)],
          ),
          shadowLow: const [
            BoxShadow(
                color: Color(0x14101C3D), blurRadius: 10, offset: Offset(0, 3)),
          ],
          shadowHigh: const [
            BoxShadow(
                color: Color(0x24101C3D),
                blurRadius: 26,
                offset: Offset(0, 10)),
          ],
          accentGlow: const [
            BoxShadow(
                color: Color(0x332456D6), blurRadius: 18, offset: Offset(0, 6)),
          ],
          cardBorder: const Color(0xFFDCE5F7),
        );

  /// Dark edition: deep navy surfaces with a lighter blue for contrast.
  const AppColors.dark()
      : this(
          background: const Color(0xFF0D111C),
          surface: const Color(0xFF151B2A),
          surfaceAlt: const Color(0xFF1D2539),
          surfaceBorder: const Color(0xFF2A344D),
          primary: const Color(0xFF7DA2FF),
          primarySoft: const Color(0xFFA3BDFF),
          primaryDeep: const Color(0xFF2456D6),
          onPrimary: const Color(0xFF07143A),
          coral: const Color(0xFFF2925C),
          coralDeep: const Color(0xFFD96A2E),
          amber: const Color(0xFFE3B364),
          green: const Color(0xFF77C79B),
          textPrimary: const Color(0xFFEAF0FF),
          textSecondary: const Color(0xFFB9C5E0),
          textFaint: const Color(0xFF8D9AB8),
          focusRing: const Color(0xFF5BB8EE),
          primaryGradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF5C86F2), Color(0xFF7DA2FF)],
          ),
          coralGradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFD96A2E), Color(0xFFF2925C)],
          ),
          shadowLow: const [
            BoxShadow(
                color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 2)),
          ],
          shadowHigh: const [
            BoxShadow(
                color: Color(0x8C000000),
                blurRadius: 24,
                offset: Offset(0, 10)),
          ],
          accentGlow: const [
            BoxShadow(
                color: Color(0x597DA2FF), blurRadius: 18, offset: Offset(0, 6)),
          ],
          cardBorder: const Color(0xFF263048),
        );

  // Canvas and surfaces
  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color surfaceBorder;

  // Primary — rose pink.
  final Color primary;
  final Color primarySoft;
  final Color primaryDeep;
  final Color onPrimary;

  // Semantic accents.
  final Color coral;
  final Color coralDeep;
  final Color amber;
  final Color green;

  // Text
  final Color textPrimary;
  final Color textSecondary;
  final Color textFaint;

  /// Visible keyboard-focus ring, drawn on top of tinted surfaces.
  final Color focusRing;

  final LinearGradient primaryGradient;
  final LinearGradient coralGradient;

  final List<BoxShadow> shadowLow;
  final List<BoxShadow> shadowHigh;

  /// Soft lift under primary actions.
  final List<BoxShadow> accentGlow;

  /// Standard hairline for cards and inputs sitting on [surface].
  final Color cardBorder;

  @override
  AppColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? surfaceBorder,
    Color? primary,
    Color? primarySoft,
    Color? primaryDeep,
    Color? onPrimary,
    Color? coral,
    Color? coralDeep,
    Color? amber,
    Color? green,
    Color? textPrimary,
    Color? textSecondary,
    Color? textFaint,
    Color? focusRing,
    LinearGradient? primaryGradient,
    LinearGradient? coralGradient,
    List<BoxShadow>? shadowLow,
    List<BoxShadow>? shadowHigh,
    List<BoxShadow>? accentGlow,
    Color? cardBorder,
  }) {
    return AppColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      surfaceBorder: surfaceBorder ?? this.surfaceBorder,
      primary: primary ?? this.primary,
      primarySoft: primarySoft ?? this.primarySoft,
      primaryDeep: primaryDeep ?? this.primaryDeep,
      onPrimary: onPrimary ?? this.onPrimary,
      coral: coral ?? this.coral,
      coralDeep: coralDeep ?? this.coralDeep,
      amber: amber ?? this.amber,
      green: green ?? this.green,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textFaint: textFaint ?? this.textFaint,
      focusRing: focusRing ?? this.focusRing,
      primaryGradient: primaryGradient ?? this.primaryGradient,
      coralGradient: coralGradient ?? this.coralGradient,
      shadowLow: shadowLow ?? this.shadowLow,
      shadowHigh: shadowHigh ?? this.shadowHigh,
      accentGlow: accentGlow ?? this.accentGlow,
      cardBorder: cardBorder ?? this.cardBorder,
    );
  }

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      surfaceBorder: Color.lerp(surfaceBorder, other.surfaceBorder, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      primaryDeep: Color.lerp(primaryDeep, other.primaryDeep, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      coral: Color.lerp(coral, other.coral, t)!,
      coralDeep: Color.lerp(coralDeep, other.coralDeep, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      green: Color.lerp(green, other.green, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textFaint: Color.lerp(textFaint, other.textFaint, t)!,
      focusRing: Color.lerp(focusRing, other.focusRing, t)!,
      primaryGradient: LinearGradient.lerp(
          primaryGradient, other.primaryGradient, t)!,
      coralGradient: LinearGradient.lerp(
          coralGradient, other.coralGradient, t)!,
      shadowLow: BoxShadow.lerpList(shadowLow, other.shadowLow, t)!,
      shadowHigh: BoxShadow.lerpList(shadowHigh, other.shadowHigh, t)!,
      accentGlow: BoxShadow.lerpList(accentGlow, other.accentGlow, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppColors &&
        other.background == background &&
        other.surface == surface &&
        other.surfaceAlt == surfaceAlt &&
        other.surfaceBorder == surfaceBorder &&
        other.primary == primary &&
        other.primarySoft == primarySoft &&
        other.primaryDeep == primaryDeep &&
        other.onPrimary == onPrimary &&
        other.coral == coral &&
        other.coralDeep == coralDeep &&
        other.amber == amber &&
        other.green == green &&
        other.textPrimary == textPrimary &&
        other.textSecondary == textSecondary &&
        other.textFaint == textFaint &&
        other.focusRing == focusRing &&
        other.primaryGradient == primaryGradient &&
        other.coralGradient == coralGradient &&
        other.cardBorder == cardBorder;
  }

  @override
  int get hashCode => Object.hash(
        background,
        surface,
        surfaceAlt,
        surfaceBorder,
        primary,
        primarySoft,
        primaryDeep,
        onPrimary,
        coral,
        coralDeep,
        amber,
        green,
        textPrimary,
        textSecondary,
        textFaint,
        focusRing,
        cardBorder,
      );
}

/// Resolves the ambient palette from the closest [Theme].
///
/// Falls back to the static edition matching the theme's brightness when the
/// active ThemeData carries no palette — only possible under a bare
/// MaterialApp (as in widget tests), never in the app itself, whose themes
/// always include the extension.
AppColors appColorsOf(BuildContext context) {
  final theme = Theme.of(context);
  return theme.extension<AppColors>() ??
      (theme.brightness == Brightness.dark
          ? const AppColors.dark()
          : const AppColors.light());
}

/// Short accessor used across the app: `context.appColors.surface`.
extension AppColorsContext on BuildContext {
  AppColors get appColors => appColorsOf(this);
}

/// The current brightness-aware palette for painters and other context-less
/// code; pass one of the static editions explicitly instead of reading a
/// global. Keeps the palette out of the data layer.
const AppColors appColorsLight = AppColors.light();
const AppColors appColorsDark = AppColors.dark();
