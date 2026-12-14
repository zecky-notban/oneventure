import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The MapLibre style asset must actually ship inside the bundle.
///
/// A `pubspec.yaml` asset entry pointing at a directory does not recurse, so
/// `assets/map/` bundles `ilocos_sur.stmp` but silently drops the `style/`
/// subdirectory one level below it. The style then resolves to a null asset key
/// on the native side, MapLibre never loads a style, and the map renders as an
/// empty surface — painted with the style's own background colour (`#FDF1F5`),
/// which is byte-identical to `AppColors.background`, so the failure is
/// invisible: it looks like an empty paper-coloured box rather than an error.
///
/// The widget tests all substitute a placeholder for the map surface (see
/// `OneVentureMap.debugSurfaceBuilder` in `widget_test.dart`), so nothing else
/// would ever catch this. These assert against the real asset bundle instead.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const stylePath = 'assets/map/style/oneventure_light.json';

  test('the MapLibre style asset is declared and present in the bundle', () async {
    // Loading it is the assertion: an asset missing from pubspec.yaml fails
    // here rather than silently resolving to nothing on the device.
    final raw = await rootBundle.loadString(stylePath);
    expect(
      raw,
      isNotEmpty,
      reason: '$stylePath is bundled but empty.',
    );
  });

  test('the bundled style parses and has the pieces MapLibre needs', () async {
    final style =
        jsonDecode(await rootBundle.loadString(stylePath)) as Map<String, dynamic>;

    expect(style['version'], 8, reason: 'MapLibre requires a v8 style spec.');

    // A background layer is what stops a failed tile fetch from looking like a
    // crash — and it is also the colour that hid this bug.
    final layers = style['layers'] as List<dynamic>;
    expect(
      layers.where((l) => (l as Map<String, dynamic>)['type'] == 'background'),
      isNotEmpty,
      reason: 'Style has no background layer, so the map has no backdrop.',
    );

    // Glyphs and sprite are fetched over the network. Labels vanish without
    // them, which reads as "the map is empty" all over again.
    expect(style['glyphs'], isNotNull, reason: 'No glyphs URL: no text renders.');
    expect(style['sprite'], isNotNull, reason: 'No sprite URL: no icons render.');

    final sources = style['sources'] as Map<String, dynamic>;
    expect(
      sources.values.map((s) => (s as Map<String, dynamic>)['type']),
      contains('vector'),
      reason: 'No vector source, so the base cartography never loads.',
    );
  });

  test('the style uses the warm paper background, not the old dark one',
      () async {
    final style =
        jsonDecode(await rootBundle.loadString(stylePath)) as Map<String, dynamic>;
    final layers = style['layers'] as List<dynamic>;
    final background = layers.firstWhere(
      (l) => (l as Map<String, dynamic>)['type'] == 'background',
    ) as Map<String, dynamic>;
    final paint = background['paint'] as Map<String, dynamic>;
    expect(paint['background-color'], 'rgb(253,241,245)');
  });
}
