import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/theme/app_colors.dart';
import 'package:oneventure/core/theme/app_theme.dart';

double _channel(double v) {
  // Colors store 0..1 doubles in newer Flutter; normalise defensively.
  final x = v <= 1.0 ? v : v / 255.0;
  return x <= 0.03928
      ? x / 12.92
      : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
}

/// Contrast ratio between two colours per WCAG 2.1.
double _contrast(Color a, Color b) {
  double luminance(Color c) {
    final r = _channel(c.r);
    final g = _channel(c.g);
    final bl = _channel(c.b);
    return 0.2126 * r + 0.7152 * g + 0.0722 * bl;
  }

  final l1 = luminance(a);
  final l2 = luminance(b);
  final lighter = l1 > l2 ? l1 : l2;
  final darker = l1 > l2 ? l2 : l1;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  for (final (name, palette) in [
    ('light', const AppColors.light()),
    ('dark', const AppColors.dark()),
  ]) {
    group('$name palette contrast', () {
      test('body text clears 4.5:1 on its surfaces', () {
        for (final (label, surface) in [
          ('background', palette.background),
          ('surface', palette.surface),
          ('surfaceAlt', palette.surfaceAlt),
        ]) {
          expect(
            _contrast(palette.textPrimary, surface),
            greaterThanOrEqualTo(4.5),
            reason: 'textPrimary on $label',
          );
          expect(
            _contrast(palette.textSecondary, surface),
            greaterThanOrEqualTo(4.5),
            reason: 'textSecondary on $label',
          );
        }
      });

      test('primary reads as button fill with onPrimary label', () {
        expect(
          _contrast(palette.primary, palette.onPrimary),
          greaterThanOrEqualTo(4.5),
          reason: 'primary fill vs onPrimary label',
        );
      });

      test('primary as text on background stays readable', () {
        expect(
          _contrast(palette.primary, palette.background),
          greaterThanOrEqualTo(4.5),
          reason: 'primary text on background',
        );
      });

      test('semantic accents clear 4.5:1 on background (badge labels)', () {
        for (final (label, color) in [
          ('coral', palette.coral),
          ('amber', palette.amber),
          ('green', palette.green),
        ]) {
          expect(
            _contrast(color, palette.background),
            greaterThanOrEqualTo(4.5),
            reason: '$label on background',
          );
        }
      });

      test('faint text is still legible (3:1 floor, large/secondary only)', () {
        expect(
          _contrast(palette.textFaint, palette.surface),
          greaterThanOrEqualTo(3.0),
          reason: 'textFaint on surface',
        );
      });

      test('borders stay visible against their surfaces', () {
        expect(
          _contrast(palette.surfaceBorder, palette.background),
          greaterThanOrEqualTo(1.2),
          reason: 'surfaceBorder vs background',
        );
      });
    });
  }

  test('both editions ship under buildAppTheme', () {
    expect(
      buildLightTheme().extension<AppColors>(),
      isA<AppColors>(),
    );
    expect(
      buildDarkTheme().extension<AppColors>(),
      isA<AppColors>(),
    );
    expect(buildLightTheme().brightness, Brightness.light);
    expect(buildDarkTheme().brightness, Brightness.dark);
  });
}
