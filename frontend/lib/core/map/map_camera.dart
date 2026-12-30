import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Mercator camera in normalised 0..1 world space; `scale` is pixels per world unit, so zoom matches the asset's minZoom values.
@immutable
class MapCamera {
  final double centerX;
  final double centerY;

  final double scale;

  const MapCamera({
    required this.centerX,
    required this.centerY,
    required this.scale,
  });

  /// Whole-district zoom floor; below 8 the lowest layer gate (`Z_AREA`) is still hidden.
  static const double minZoom = 8.0;

  static const double maxZoom = 17.0;

  /// Fits the map's full width across the viewport; the extract is ~20x62 km, so fitting height would crop the district on a tall phone.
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

  Offset toScreen(double wx, double wy, Size size) => Offset(
        (wx - centerX) * scale + size.width / 2,
        (wy - centerY) * scale + size.height / 2,
      );

  Offset toWorld(Offset local, Size size) => Offset(
        (local.dx - size.width / 2) / scale + centerX,
        (local.dy - size.height / 2) / scale + centerY,
      );

  /// Visible world rect, grown by [marginFraction] so features do not pop at the edge mid-gesture.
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

  MapCamera clampTo(Size size) {
    final clampedScale = scale.clamp(
      pow(2.0, minZoom).toDouble(),
      pow(2.0, maxZoom).toDouble(),
    );

    // Allow panning until the map edge reaches the viewport centre; beyond that shows void.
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
