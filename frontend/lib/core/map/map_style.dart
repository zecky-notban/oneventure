import 'package:flutter/material.dart';

/// Muted cartography colours per theme brightness so overlays and the live marker read clearly on top.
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

  static const double roadCasingExtra = 1.6;

  static const double roadCasingPadding = 1.2;

  /// Stroke width in logical pixels at the given zoom; widths grow with zoom so roads stay crisp when zooming in.
  static double roadWidth(int roadClass, double zoom) {
    final base = _roadBase[roadClass.clamp(0, _roadBase.length - 1)];
    return (base * roadWidthScale(zoom)).clamp(0.7, 12.0);
  }

  /// Casing width: the road surface plus a dark rim that keeps the network legible against the backdrop.
  static double roadCasingWidth(int roadClass, double zoom) =>
      roadWidth(roadClass, zoom) + roadCasingPadding;

  /// Darker, cooler road sibling for the casing pass; [Color.lerp] keeps the road's hue instead of collapsing to black.
  static Color roadCasing(MapPalette palette, int roadClass) {
    final color = palette.roadColors[roadClass % palette.roadColors.length];
    return Color.lerp(color, palette.roadCasingTint, 0.62)!;
  }

  /// Width multiplier by zoom: thins below zoom 9 to avoid a solid mat, then widens steadily.
  static double roadWidthScale(double zoom) {
    final t = (zoom - 8.0).clamp(0.0, 9.0);
    return 0.62 + t * 0.085;
  }

  static const double waterwayWidth = 1.8;

  /// Zoom at which buildings start drawing; below this they are sub-pixel. Must match `Z_BUILDING` in `tools/build_map.py`.
  static const double buildingZoom = 14.0;

  /// Zoom at which building outlines are added; stroking is much costlier than filling.
  static const double buildingStrokeZoom = 15.5;

  /// Frame budget for buildings; better to show fewer than to drop frames while panning.
  static const int buildingBudget = 6000;

  /// Tighter building cap during gestures, when dropped frames are most noticeable.
  static const int buildingBudgetFast = 1200;

  static const double labelMinZoom = 12.0;

  /// Above this zoom there is room for more labels.
  static const double labelDenseZoom = 15.0;
  static const int labelBudgetDense = 56;
  static const int labelBudgetSparse = 24;

  static const double tapSlop = 12.0;

  /// Screen-space marker hit radius, constant across zoom and sized for a thumb on a small phone.
  static const double markerTapRadius = 32.0;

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
