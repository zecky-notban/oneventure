import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Mercator camera over the map's normalised 0..1 coordinate space.
///
/// `scale` is **pixels per world unit**, where one world unit is the whole
/// extract. That makes `zoom` directly comparable with the `minZoom` values
/// baked into the blob by `tools/build_map.py`:
///
///   zoom 9  ~8 km across a phone   whole district
///   zoom 13 ~1 km                  neighbourhood
///   zoom 16 ~120 m                 street level, where buildings appear
///
/// The projection means screenY grows downward but Mercator y grows northward,
/// which is why [centerY] is inverted here once and nowhere else.
@immutable
class MapCamera {
  /// Centre of the viewport in normalised world coordinates.
  final double centerX;
  final double centerY;

  /// Pixels per world unit.
  final double scale;

  const MapCamera({
    required this.centerX,
    required this.centerY,
    required this.scale,
  });

  /// Smallest usable zoom — the whole district on screen.
  ///
  /// Not arbitrary: the lowest gate baked into any layer is `Z_AREA` (8), so
  /// allowing zoom 7 let a pinch-out land on a frame where every layer is
  /// still hidden and the user sees nothing but the backdrop. Zoom 7 is also
  /// ~3x wider than the extract, so most of it would be empty anyway.
  static const double minZoom = 8.0;

  /// Largest usable zoom — a single street.
  static const double maxZoom = 17.0;

  /// Zoom that fits the map's full width across the viewport.
  ///
  /// Keyed off width rather than the smaller axis: the extract is roughly 20 km
  /// wide and 62 km tall, so fitting the shorter axis would crop the district
  /// horizontally on any tall phone. [padding] shrinks the fit slightly so the
  /// edges are not flush against the bezel.
  static double zoomToFit(Size size, {double padding = 1.06}) {
    if (size.width <= 0) return minZoom;
    final target = size.width / padding;
    return (log(target) / ln2).clamp(minZoom, maxZoom);
  }

  double get zoom => (log(scale) / ln2).clamp(minZoom, maxZoom);

  MapCamera copyWith({double? centerX, double? centerY, double? scale}) {
    return MapCamera(
      centerX: centerX ?? this.centerX,
      centerY: centerY ?? this.centerY,
      scale: scale ?? this.scale,
    );
  }

  /// World units -> local pixels.
  Offset toScreen(double wx, double wy, Size size) => Offset(
        (wx - centerX) * scale + size.width / 2,
        (wy - centerY) * scale + size.height / 2,
      );

  /// Local pixels -> world units.
  Offset toWorld(Offset local, Size size) => Offset(
        (local.dx - size.width / 2) / scale + centerX,
        (local.dy - size.height / 2) / scale + centerY,
      );

  /// The visible world rectangle, optionally grown by [marginFraction] on each
  /// side so features do not pop at the edge mid-gesture.
  Rect visibleRect(Size size, {double marginFraction = 0.05}) {
    final halfW = size.width / 2 / scale;
    final halfH = size.height / 2 / scale;
    final m = marginFraction;
    return Rect.fromLTRB(
      centerX - halfW * (1 + m),
      centerY - halfH * (1 + m),
      centerX + halfW * (1 + m),
      centerY + halfH * (1 + m),
    );
  }

  /// Clamps the centre so the viewport cannot be dragged into empty space
  /// entirely, and the scale into the legal zoom band.
  MapCamera clampTo(Size size) {
    final clampedScale = scale.clamp(
      pow(2.0, minZoom).toDouble(),
      pow(2.0, maxZoom).toDouble(),
    );

    // Allow the map to be panned until its edge reaches the viewport centre,
    // which is the usual forgiving behaviour; anything beyond that shows void.
    final halfW = size.width / 2 / clampedScale;
    final halfH = size.height / 2 / clampedScale;
    final maxX = max(0.5, 1.0 - halfW * 0.35);
    final maxY = max(0.5, 1.0 - halfH * 0.35);

    return MapCamera(
      centerX: centerX.clamp(0.0, maxX),
      centerY: centerY.clamp(0.0, maxY),
      scale: clampedScale,
    );
  }

  /// Zooms by [factor] while keeping the world point under [focal] fixed.
  MapCamera zoomAround(Offset focal, Size size, double factor) {
    final before = toWorld(focal, size);
    final nextScale = (scale * factor).clamp(
      pow(2.0, minZoom).toDouble(),
      pow(2.0, maxZoom).toDouble(),
    );
    final candidate = copyWith(scale: nextScale);
    // Solve for the centre that keeps `before` under `focal` at the new scale.
    final centerX = before.dx - (focal.dx - size.width / 2) / nextScale;
    final centerY = before.dy - (focal.dy - size.height / 2) / nextScale;
    return candidate.copyWith(centerX: centerX, centerY: centerY).clampTo(size);
  }

  @override
  bool operator ==(Object other) =>
      other is MapCamera &&
      other.centerX == centerX &&
      other.centerY == centerY &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(centerX, centerY, scale);

  @override
  String toString() =>
      'MapCamera(center: ${centerX.toStringAsFixed(4)}, '
      '${centerY.toStringAsFixed(4)}, zoom ${zoom.toStringAsFixed(2)})';
}
