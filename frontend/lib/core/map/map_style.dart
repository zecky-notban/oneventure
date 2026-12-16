import 'package:flutter/material.dart';

/// The colours the offline cartography is painted with, per theme brightness.
///
/// Deliberately muted: the map is context behind the app's content, so it sits
/// below the pink accent in the visual hierarchy and lets the coral live-marker
/// and the tourist-spot overlays read clearly on top. The dark edition keeps
/// the same muted role structure on plum-night surfaces.
@immutable
class MapPalette {
  final Color backdrop;
  final Color landuseFill;
  final Color greenFill;
  final Color waterFill;
  final Color buildingFill;
  final Color buildingStroke;
  final List<Color> roadColors;
  final Color roadCasingTint;
  final List<Color> waterwayColors;
  final Color labelHalo;
  final Color labelFill;
  final Color poiPlace;
  final Color poiHeritage;
  final Color poiAmenity;
  final Color poiLeisure;
  final Color poiOther;

  const MapPalette({
    required this.backdrop,
    required this.landuseFill,
    required this.greenFill,
    required this.waterFill,
    required this.buildingFill,
    required this.buildingStroke,
    required this.roadColors,
    required this.roadCasingTint,
    required this.waterwayColors,
    required this.labelHalo,
    required this.labelFill,
    required this.poiPlace,
    required this.poiHeritage,
    required this.poiAmenity,
    required this.poiLeisure,
    required this.poiOther,
  });

  /// Daytime paper edition.
  static const MapPalette light = MapPalette(
    backdrop: Color(0xFFFDF1F5),
    landuseFill: Color(0xFFF7E3EB),
    greenFill: Color(0xFFE4EFE6),
    waterFill: Color(0xFFDCE8F5),
    buildingFill: Color(0xFFF3DDE5),
    buildingStroke: Color(0xFFE4C6D1),
    roadColors: [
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
    ],
    roadCasingTint: Color(0xFF2B2233),
    waterwayColors: [
      Color(0xFF3E8ECC), // 0 river
      Color(0xFF367DB5), // 1 canal
      Color(0xFF2C6A9C), // 2 stream / ditch
    ],
    labelHalo: Color(0xE6FFF9FB),
    labelFill: Color(0xFF3A2430),
    poiPlace: Color(0xFFC42A61),
    poiHeritage: Color(0xFF9A6412),
    poiAmenity: Color(0xFF5A4350),
    poiLeisure: Color(0xFF2F7D5B),
    poiOther: Color(0xFF755B68),
  );

  /// Nighttime plum edition — same roles, lifted for dark surfaces.
  static const MapPalette dark = MapPalette(
    backdrop: Color(0xFF1C1218),
    landuseFill: Color(0xFF241820),
    greenFill: Color(0xFF16261C),
    waterFill: Color(0xFF142433),
    buildingFill: Color(0xFF2A1D27),
    buildingStroke: Color(0xFF382838),
    roadColors: [
      Color(0xFF93A7C0), // 0 motorway
      Color(0xFF8A9DB6), // 1 trunk
      Color(0xFF8295AE), // 2 primary
      Color(0xFF7A8CA5), // 3 secondary
      Color(0xFF72859D), // 4 tertiary
      Color(0xFF6A7C94), // 5 residential
      Color(0xFF62748B), // 6 unclassified
      Color(0xFF5C6E85), // 7 living_street
      Color(0xFF576985), // 8 pedestrian
      Color(0xFF516078), // 9 service
      Color(0xFF4C5A70), // 10 footway
      Color(0xFF4C5A70), // 11 track/path/steps/cycleway
    ],
    roadCasingTint: Color(0xFF0F0B12),
    waterwayColors: [
      Color(0xFF2E5F86), // 0 river
      Color(0xFF2A5476), // 1 canal
      Color(0xFF234765), // 2 stream / ditch
    ],
    labelHalo: Color(0xE61C1218),
    labelFill: Color(0xFFE8D8E0),
    poiPlace: Color(0xFFE96A97),
    poiHeritage: Color(0xFFE3B364),
    poiAmenity: Color(0xFFD0B7C2),
    poiLeisure: Color(0xFF77C79B),
    poiOther: Color(0xFFA98D99),
  );

  static MapPalette of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  Color poiColor(String kind) => switch (kind) {
        'place' => poiPlace,
        'tourism' => poiHeritage,
        'historic' => poiHeritage,
        'amenity' => poiAmenity,
        'shop' => poiAmenity,
        'leisure' => poiLeisure,
        'natural' => poiAmenity,
        _ => poiOther,
      };
}

/// Geometry and zoom rules for the cartography; colours live in [MapPalette].
abstract final class MapStyle {
  /// Cartography colours for [brightness].
  static MapPalette paletteOf(Brightness brightness) =>
      MapPalette.of(brightness);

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

  /// Darker, cooler sibling of the palette's roads used for the casing pass.
  ///
  /// Derived with [Color.lerp] rather than by scaling channels, so the casing
  /// keeps the road's hue instead of collapsing to black.
  static Color roadCasing(MapPalette palette, int roadClass) {
    final color = palette.roadColors[roadClass % palette.roadColors.length];
    return Color.lerp(color, palette.roadCasingTint, 0.62)!;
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

  static const double waterwayWidth = 1.8;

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
