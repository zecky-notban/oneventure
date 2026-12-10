import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Cartographic styling for the map.
///
/// Deliberately muted: the map is context behind the app's content, so it sits
/// below the pink accent in the visual hierarchy and lets the coral live-marker
/// and the tourist-spot overlays read clearly on top.
abstract final class MapStyle {
  /// Map backdrop — the same soft rose paper as [AppColors.background].
  static const Color backdrop = Color(0xFFFDF1F5);

  // Areas — subtle hue separation so landcover reads at a glance without the
  // map shouting over the app's content on top of it.
  static const Color landuseFill = Color(0xFFF7E3EB);
  static const Color greenFill = Color(0xFFE4EFE6);
  static const Color waterFill = Color(0xFFDCE8F5);
  static const Color buildingFill = Color(0xFFF3DDE5);
  static const Color buildingStroke = Color(0xFFE4C6D1);

  // Lines, indexed by highway class. Roads stay a cool slate so they read
  // clearly against the rose paper, and are graded so the network hierarchy is
  // obvious: motorways glow softly, footpaths whisper.
  static const List<Color> roadColors = [
    Color(0xFF5F7186), // 0 motorway
    Color(0xFF67798E), // 1 trunk
    Color(0xFF70829A), // 2 primary
    Color(0xFF798BA3), // 3 secondary
    Color(0xFF8394AB), // 4 tertiary
    Color(0xFF8C9DB3), // 5 residential
    Color(0xFF96A6BB), // 6 unclassified
    Color(0xFF9EACC0), // 7 living_street
    Color(0xFFA4B2C5), // 8 pedestrian
    Color(0xFFABB8C9), // 9 service
    Color(0xFFB2BDCD), // 10 footway
    Color(0xFFB2BDCD), // 11 track/path/steps/cycleway
  ];

  /// Base stroke widths in logical pixels at zoom 12, indexed by highway class.
  static const List<double> _roadBase = [
    5.4, // 0 motorway
    4.6, // 1 trunk
    3.8, // 2 primary
    3.2, // 3 secondary
    2.7, // 4 tertiary
    2.1, // 5 residential
    1.8, // 6 unclassified
    1.7, // 7 living_street
    1.7, // 8 pedestrian
    1.3, // 9 service
    1.2, // 10 footway
    1.2, // 11 track/path/steps/cycleway
  ];

  /// How much wider than its road surface a casing is drawn.
  static const double roadCasingExtra = 1.6;

  /// Extra logical pixels a casing adds on top of [roadWidth].
  static const double roadCasingPadding = 1.2;

  /// Stroke widths in logical pixels at the given zoom.
  ///
  /// Widths *grow* with zoom rather than shrinking: the previous taper drove
  /// every class down to 0.5x of its base from zoom 12 upward, so a residential
  /// street rendered at 0.75 px and footpaths at 0.6 px — below the threshold
  /// where anti-aliasing renders them as anything but a smear. Zooming in is
  /// how you look for roads, so that is exactly when they must be crisp.
  static double roadWidth(int roadClass, double zoom) {
    final base = _roadBase[roadClass.clamp(0, _roadBase.length - 1)];
    return (base * roadWidthScale(zoom)).clamp(0.7, 12.0);
  }

  /// Casing width for [roadClass]: the road surface plus a dark rim.
  ///
  /// The casing is what makes the network legible against a dark backdrop —
  /// without it a pale 2 px road on a pale building reads as one ambiguous
  /// shape rather than a street between blocks.
  static double roadCasingWidth(int roadClass, double zoom) =>
      roadWidth(roadClass, zoom) + roadCasingPadding;

  /// Darker, cooler sibling of [roadColors] used for the casing pass.
///
/// Derived with [Color.lerp] rather than by scaling channels, so the casing
/// keeps the road's hue instead of collapsing to black.
static Color roadCasing(int roadClass) {
    final color = roadColors[roadClass % roadColors.length];
    return Color.lerp(color, const Color(0xFF2B2233), 0.62)!;
  }

  /// Multiplier applied to every class's base width at [zoom].
  ///
  /// Below zoom 9 roads thin out so a district overview does not turn into a
  /// solid mat; from there they widen steadily right up to and past the zoom
  /// ceiling, so widths never plateau inside the range a user can reach.
  static double roadWidthScale(double zoom) {
    final t = (zoom - 8.0).clamp(0.0, 9.0);
    return 0.62 + t * 0.085;
  }

  static const List<Color> waterwayColors = [
    Color(0xFF3E8ECC), // 0 river
    Color(0xFF367DB5), // 1 canal
    Color(0xFF2C6A9C), // 2 stream / ditch
  ];

  static const double waterwayWidth = 1.8;

  // Text
  static const Color labelHalo = Color(0xE6FFF9FB);
  static const Color labelFill = Color(0xFF3A2430);

  /// Zoom at which individual buildings start drawing.
  ///
  /// Below this a building is sub-pixel, so drawing 90k of them costs a lot and
  /// shows almost nothing. Must stay in step with `Z_BUILDING` in
  /// `tools/build_map.py`.
  static const double buildingZoom = 14.0;

  /// Zoom at which building outlines are added. Stroking a large compound path
  /// is markedly more expensive than filling it, so it is only worth doing once
  /// individual footprints are large enough to read.
  static const double buildingStrokeZoom = 15.5;

  /// Safety valve: if more than this many buildings land in the viewport in one
  /// frame, stop drawing the remainder. Better to show roads than to drop
  /// frames while panning.
  static const int buildingBudget = 6000;

  /// Tighter cap for gesture frames. Unregistered footprints are already
  /// filtered out upstream, so this only bites in a dense town centre — which
  /// is exactly where a dropped frame is most noticeable.
  static const int buildingBudgetFast = 1200;

  // Labels
  static const double labelMinZoom = 12.0;

  /// Above this zoom there is room for more labels.
  static const double labelDenseZoom = 15.0;
  static const int labelBudgetDense = 56;
  static const int labelBudgetSparse = 24;

  static const double tapSlop = 12.0;

  /// Screen-space radius for hitting an app marker. Constant across zoom so
  /// markers stay easy to tap when zoomed out. Sized so a thumb on a 4-inch
  /// phone lands on a pin without needing precision.
  static const double markerTapRadius = 32.0;

  /// Colour for a POI by tag key.
  static Color poiColor(String kind) => switch (kind) {
        'place' => AppColors.cyan,
        'tourism' => AppColors.amber,
        'historic' => AppColors.amber,
        'amenity' => AppColors.textSecondary,
        'shop' => AppColors.textSecondary,
        'leisure' => AppColors.green,
        'natural' => AppColors.textSecondary,
        _ => AppColors.textFaint,
      };

  /// Human-readable description of a tapped feature, for the inspect sheet.
  static String describeLayer(String layer) => switch (layer) {
        'building' => 'Building',
        'highway' => 'Road',
        'water' => 'Water body',
        'waterway' => 'Waterway',
        'green' => 'Open space',
        'landuse' => 'Land use',
        _ => 'Feature',
      };

  static String describeRoadClass(int cls) => switch (cls) {
        0 => 'Motorway',
        1 => 'Trunk road',
        2 => 'Primary road',
        3 => 'Secondary road',
        4 => 'Tertiary road',
        5 => 'Residential road',
        6 => 'Unclassified road',
        7 => 'Living street',
        8 => 'Pedestrian way',
        9 => 'Service road',
        10 => 'Footpath',
        11 => 'Path',
        _ => 'Road',
      };

  static String describeWaterwayClass(int cls) => switch (cls) {
        0 => 'River',
        1 => 'Canal',
        2 => 'Stream',
        _ => 'Waterway',
      };

  static String describeBuilding(String? raw) {
    if (raw == null || raw.isEmpty || raw == 'yes') return 'Building';
    return raw[0].toUpperCase() + raw.substring(1);
  }
}
