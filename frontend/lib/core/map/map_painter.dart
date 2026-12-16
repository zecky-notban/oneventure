import 'package:flutter/material.dart';

import 'map_camera.dart';
import 'map_data.dart';
import 'map_style.dart';

/// An optional marker drawn on top of the base cartography.
///
/// This is how oneVenture's own tourist spots appear on the map: they arrive from
/// the backend at runtime and are **not** baked into the `.stmp` blob, so the
/// team can add places without regenerating the asset.
@immutable
class MapMarkerOverlay {
  /// Normalised 0..1 world position.
  final double x;
  final double y;
  final String label;
  final Color color;
  final bool selected;

  const MapMarkerOverlay({
    required this.x,
    required this.y,
    required this.label,
    this.color = const Color(0xFFC42A61),
    this.selected = false,
  });
}

/// Per-frame counters, for tests and the debug overlay. Not read in release.
@immutable
class MapPaintStats {
  /// Features whose bounding box overlapped the viewport.
  final int visited;

  /// Features actually traced into a path.
  final int drawn;

  /// `drawPath` calls issued. This is the number that determines cost: with
  /// batching it stays proportional to style buckets, not to feature count.
  final int drawCalls;

  /// Labels laid out or reused this frame.
  final int labels;

  const MapPaintStats({
    required this.visited,
    required this.drawn,
    required this.drawCalls,
    required this.labels,
  });

  @override
  String toString() =>
      'visited=$visited drawn=$drawn drawCalls=$drawCalls labels=$labels';
}

/// Draws the base cartography.
///
/// Performance shape, which is the whole point of this class:
///
///  * **Never iterates all 96k features.** Each frame it asks [MapIndex] for
///    the features whose bounding box overlaps the viewport, filtered by the
///    zoom at which each class becomes visible.
///  * **Batches.** Every feature in a style bucket is appended to one compound
///    [Path] and the whole bucket is issued as a single `drawPath`. Drawing
///    4,000 buildings is one draw call, not 8,000 (fill *and* stroke each).
///  * **Caches text layout.** Label [TextPainter]s are laid out once per unique
///    string, not once per frame.
class MapPainter extends CustomPainter {
  final MapData data;
  final MapCamera camera;
  final List<MapMarkerOverlay> markers;
  final bool showLabels;

  /// Low-detail mode, used for every frame of a pan, pinch or fling.
  ///
  /// Trims the two costs that scale with feature count — building outlines and
  /// anti-aliasing — because a frame that lands late is worse than one that is
  /// briefly softer.
  final bool fast;

  /// Cartography colours for this painter, chosen by the theme the map lives
  /// in (see [MapPalette.of]).
  final MapPalette palette;

  /// Reports per-frame counters. Set by tests and the debug overlay.
  final void Function(MapPaintStats stats)? onStats;

  MapPainter({
    required this.data,
    required this.camera,
    this.markers = const [],
    this.showLabels = true,
    this.fast = false,
    this.palette = MapPalette.light,
    this.onStats,
  })  : // Cached paints: building these per frame allocated dozens of objects
        // and showed up in profile traces. Everything here is immutable per
        // style, so building them once per painter instance is safe to share
        // across frames.
        _backdropPaint = Paint()..color = palette.backdrop,
        _landusePaint = _fillPaint(palette.landuseFill),
        _greenPaint = _fillPaint(palette.greenFill),
        _waterPaint = _fillPaint(palette.waterFill),
        _buildingFillPaint = _fillPaint(palette.buildingFill) {
    _buildingStrokePaint = Paint()
      ..color = palette.buildingStroke
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
  }

  // Reused across frames so panning does not re-allocate the whole label set.
  static final Map<String, TextPainter> _textCache = {};

  final Paint _backdropPaint;
  final Paint _landusePaint;
  final Paint _greenPaint;
  final Paint _waterPaint;
  final Paint _buildingFillPaint;
  late final Paint _buildingStrokePaint;

  static Paint _fillPaint(Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  /// Stroked paint whose width depends on zoom; built lazily and refreshed
  /// only when the width actually changes.
  ///
  /// [antialias] is off in [MapPainter.fast] mode: it roughly doubles the
  /// rasterisation cost of every stroke, which is the wrong trade while the
  /// map is moving under a finger.
  static Paint _strokePaint(Color color, double width, {bool antialias = true}) {
    final key = (color.toARGB32() * 2 + (antialias ? 0 : 1)) * 1000 +
        (width * 10).round();
    var paint = _strokeCache[key];
    if (paint == null) {
      paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = antialias;
      _strokeCache[key] = paint;
    }
    paint.strokeWidth = width;
    return paint;
  }

  static final Map<int, Paint> _strokeCache = {};

  int _visited = 0;
  int _drawn = 0;
  int _drawCalls = 0;
  int _labelCount = 0;

  @override
  void paint(Canvas canvas, Size size) {
    _visited = 0;
    _drawn = 0;
    _drawCalls = 0;
    _labelCount = 0;

    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, _backdropPaint);

    final zoom = camera.zoom;
    final visible = camera.visibleRect(size);

    // One transform for the whole map: world (0..1) -> screen pixels.
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(camera.scale);
    canvas.translate(-camera.centerX, -camera.centerY);

    for (final layer in data.layers) {
      if (layer.isEmpty) continue;
      switch (layer.name) {
        case 'landuse':
          _fillLayer(canvas, layer, visible, zoom, _landusePaint);
        case 'green':
          _fillLayer(canvas, layer, visible, zoom, _greenPaint);
        case 'water':
          _fillLayer(canvas, layer, visible, zoom, _waterPaint);
        case 'building':
          _paintBuildings(canvas, layer, visible, zoom);
        case 'waterway':
          _paintWaterways(canvas, layer, visible, zoom);
        case 'highway':
          _paintRoads(canvas, layer, visible, zoom);
      }
    }

    canvas.restore();

    if (showLabels) {
      _paintLabels(canvas, size, visible, zoom);
    }

    // Markers stay in screen space so they keep a constant pixel size.
    for (final marker in markers) {
      _paintMarker(canvas, size, marker);
    }

    onStats?.call(MapPaintStats(
      visited: _visited,
      drawn: _drawn,
      drawCalls: _drawCalls,
      labels: _labelCount,
    ));
  }

  // ------------------------------------------------------------- by layer

  /// Fills every visible area in one call. Areas within a layer share a fill
  /// colour, so a single compound path is enough.
  void _fillLayer(
    Canvas canvas,
    MapLayer layer,
    Rect visible,
    double zoom,
    Paint fillPaint,
  ) {
    final minZoom = _layerMinZoom(layer);
    if (zoom < minZoom) return;

    final path = Path();
    var any = false;
    data.index.forEachInRect(
      visible.left,
      visible.top,
      visible.right,
      visible.bottom,
      (f) {
        _visited++;
        if (!data.featureIsArea(f)) return;
        if (_appendPath(path, f)) {
          _drawn++;
          any = true;
        }
      },
      layerIndex: layer.index,
    );
    if (!any) return;
    canvas.drawPath(path, fillPaint);
    _drawCalls++;
  }

  void _paintBuildings(Canvas canvas, MapLayer layer, Rect visible, double zoom) {
    if (zoom < MapStyle.buildingZoom) return;

    final minZoom = _layerMinZoom(layer);
    if (zoom < minZoom) return;

    // Two batched paths: one fill, one stroke. Stroking each building
    // separately was costing as much as the fill itself.
    final fillPath = Path();
    final strokePath = Path();
    var any = false;
    var drawn = 0;
    final budget = fast ? MapStyle.buildingBudgetFast : MapStyle.buildingBudget;

    data.index.forEachInRect(
      visible.left,
      visible.top,
      visible.right,
      visible.bottom,
      (f) {
        // Unnamed footprints are not registered places, so they are not part
        // of the map. Skipping them here rather than after the fact is what
        // keeps this loop cheap: the extract has ~90k of them and a couple of
        // hundred worth showing.
        if (!data.featureIsRegistered(f)) return;
        _visited++;
        if (!data.featureIsArea(f)) return;
        if (drawn >= budget) return;
        if (_appendPath(fillPath, f)) {
          _appendPath(strokePath, f);
          _drawn++;
          drawn++;
          any = true;
        }
      },
      layerIndex: layer.index,
    );
    if (!any) return;

    canvas.drawPath(fillPath, _buildingFillPaint);
    _drawCalls++;

    if (!fast && zoom >= MapStyle.buildingStrokeZoom) {
      final strokeWidth = 0.7 / camera.scale;
      _buildingStrokePaint.strokeWidth = strokeWidth;
      canvas.drawPath(strokePath, _buildingStrokePaint);
      _drawCalls++;
    }
  }

  void _paintWaterways(Canvas canvas, MapLayer layer, Rect visible, double zoom) {
    final byClass = <int, Path>{};
    data.index.forEachInRect(
      visible.left,
      visible.top,
      visible.right,
      visible.bottom,
      (f) {
        _visited++;
        final cls = data.featureClass[f];
        if (cls < layer.classMinZoom.length && zoom < layer.classMinZoom[cls]) {
          return;
        }
        if (_appendPath(byClass.putIfAbsent(cls, () => Path()), f)) _drawn++;
      },
      layerIndex: layer.index,
    );

    for (final entry in byClass.entries) {
      canvas.drawPath(
        entry.value,
        _strokePaint(
          palette.waterwayColors[entry.key % palette.waterwayColors.length],
          MapStyle.waterwayWidth / camera.scale,
          antialias: !fast,
        ),
      );
      _drawCalls++;
    }
  }

  void _paintRoads(Canvas canvas, MapLayer layer, Rect visible, double zoom) {
    // One path per class: 12 classes means at most 24 draw calls regardless of
    // how many road segments are on screen.
    final byClass = <int, Path>{};
    data.index.forEachInRect(
      visible.left,
      visible.top,
      visible.right,
      visible.bottom,
      (f) {
        _visited++;
        final cls = data.featureClass[f];
        if (cls < layer.classMinZoom.length && zoom < layer.classMinZoom[cls]) {
          return;
        }
        if (_appendPath(byClass.putIfAbsent(cls, () => Path()), f)) _drawn++;
      },
      layerIndex: layer.index,
    );

    // Thinnest first so the hierarchy reads as a network rather than a mat.
    final classes = byClass.keys.toList()
      ..sort((a, b) => MapStyle.roadWidth(a, zoom)
          .compareTo(MapStyle.roadWidth(b, zoom)));

    // Two passes: every casing first, then every road surface. Drawing each
    // class as casing-then-surface instead would let a major road's casing
    // paint over the minor roads meeting it.
    for (final roadClass in classes) {
      canvas.drawPath(
        byClass[roadClass]!,
        _strokePaint(
          MapStyle.roadCasing(palette, roadClass),
          MapStyle.roadCasingWidth(roadClass, zoom) / camera.scale,
          antialias: !fast,
        ),
      );
      _drawCalls++;
    }

    for (final roadClass in classes) {
      canvas.drawPath(
        byClass[roadClass]!,
        _strokePaint(
          palette.roadColors[roadClass % palette.roadColors.length],
          MapStyle.roadWidth(roadClass, zoom) / camera.scale,
          antialias: !fast,
        ),
      );
      _drawCalls++;
    }
  }

  /// Appends a feature's vertices to [path]. Returns false if it was skipped.
  ///
  /// Areas are closed implicitly here rather than being stored with a repeated
  /// closing vertex, which is how the blob stores rings.
  bool _appendPath(Path path, int feature) {
    final start = data.featureStart[feature];
    final count = data.featureCount[feature];
    if (count < 2) return false;
    path.moveTo(data.nx[start], data.ny[start]);
    final end = start + count;
    for (var i = start + 1; i < end; i++) {
      path.lineTo(data.nx[i], data.ny[i]);
    }
    if (data.featureIsArea(feature)) path.close();
    return true;
  }

  double _layerMinZoom(MapLayer layer) => layer.classMinZoom.isEmpty
      ? 12.0
      : layer.classMinZoom.reduce((a, b) => a < b ? a : b).toDouble();

  // ------------------------------------------------------------- labels

  void _paintLabels(Canvas canvas, Size size, Rect visible, double zoom) {
    if (zoom < MapStyle.labelMinZoom) return;
    final maxLabels = zoom >= MapStyle.labelDenseZoom
        ? MapStyle.labelBudgetDense
        : MapStyle.labelBudgetSparse;

    var drawn = 0;
    // Screen-space boxes already occupied by a label. Without this the budget
    // fills up with names stacked on the same few pixels: plenty of labels
    // drawn, none of them readable.
    final placed = <Rect>[];

    // Ordered by label rank, not blob order: a town name must beat a shop for
    // the budget, otherwise whichever Overpass happened to emit first wins and
    // most of the district goes unnamed.
    for (final poi in data.poisByLabelPriority) {
      if (drawn >= maxLabels) break;
      final label = poi.label!;
      final x = data.nx[poi.pointIndex];
      final y = data.ny[poi.pointIndex];
      if (x < visible.left || x > visible.right) continue;
      if (y < visible.top || y > visible.bottom) continue;
      final rect = _drawLabel(
        canvas,
        size,
        label,
        x,
        y,
        palette.poiColor(poi.kind),
        poi.kind == 'place' ? 12 : 10,
        poi.kind == 'place' ? FontWeight.w600 : FontWeight.w500,
        occupied: placed,
      );
      // A label nobody can read is worse than a missing one: it hides the good
      // ones underneath it. Rejected labels return null and cost no budget.
      if (rect == null) continue;
      placed.add(rect);
      drawn++;
      _labelCount++;
    }

    final roads = data.layerNamed('highway');
    if (roads == null) return;

    for (var i = 0; i < roads.featureCount && drawn < maxLabels; i++) {
      final f = roads.featureOffset + i;
      if (!data.featureHasLabel(f)) continue;
      final label = data.featureLabelText(f);
      if (label == null) continue;

      // Anchor on the middle vertex so the label sits on the road.
      final mid = data.featureStart[f] + data.featureCount[f] ~/ 2;
      final x = data.nx[mid];
      final y = data.ny[mid];
      if (x < visible.left || x > visible.right) continue;
      if (y < visible.top || y > visible.bottom) continue;
      final rect = _drawLabel(canvas, size, label, x, y, palette.labelFill, 9.5,
          FontWeight.w500, occupied: placed);
      if (rect == null) continue;
      placed.add(rect);
      drawn++;
      _labelCount++;
    }
  }

  /// Lays out and paints one label, returning the screen-space box it occupies.
  ///
  /// Returns null — without painting — when the box would overlap something in
  /// [occupied], so the caller can try the next candidate instead of drawing a
  /// name on top of a name. Pass null for [occupied] to always paint, which is
  /// what marker labels want.
  Rect? _drawLabel(
    Canvas canvas,
    Size size,
    String text,
    double wx,
    double wy,
    Color color,
    double fontSize,
    FontWeight weight, {
    double belowBy = 0,
    List<Rect>? occupied,
  }) {
    final painter = _textPainterFor(text, color, fontSize, weight);
    final screen = camera.toScreen(wx, wy, size);
    final offset = Offset(
      screen.dx - painter.width / 2,
      screen.dy - painter.height - 3 + belowBy,
    );
    final box = Rect.fromLTWH(
      offset.dx - 2,
      offset.dy - 2,
      painter.width + 4,
      painter.height + 4,
    );
    if (occupied != null && occupied.any((p) => p.overlaps(box))) return null;
    // Cheap halo: a stroked box behind the laid-out line, not a glyph outline.
    canvas.drawRect(
      Rect.fromLTWH(
        offset.dx - 1.5,
        offset.dy - 1,
        painter.width + 3,
        painter.height + 2,
      ),
      Paint()..color = palette.labelHalo,
    );
    painter.paint(canvas, offset);
    return box;
  }

  /// Lays out each unique string once and reuses the result. Text layout is
  /// expensive enough that doing it per frame was a major cost while panning.
  static TextPainter _textPainterFor(
    String text,
    Color color,
    double fontSize,
    FontWeight weight,
  ) {
    final key = '$fontSize|${weight.value}|${color.toARGB32()}|$text';
    final cached = _textCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _textCache[key] = painter;
    return painter;
  }

  @visibleForTesting
  static void clearTextCache() => _textCache.clear();

  static int get textCacheSize => _textCache.length;

  // ------------------------------------------------------------- markers

  void _paintMarker(Canvas canvas, Size size, MapMarkerOverlay marker) {
    final screen = camera.toScreen(marker.x, marker.y, size);
    if (screen.dx < -40 || screen.dy < -40 ||
        screen.dx > size.width + 40 || screen.dy > size.height + 40) {
      return;
    }

    final pinRadius = marker.selected ? 9.0 : 7.0;
    canvas.drawCircle(
      screen,
      pinRadius * 2.1,
      Paint()..color = marker.color.withValues(alpha: 0.22),
    );
    canvas.drawCircle(screen, pinRadius, Paint()..color = marker.color);

    if (marker.selected) {
      canvas.drawCircle(
        screen,
        pinRadius,
        Paint()
          ..color = palette.backdrop
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      _drawLabel(
        canvas,
        size,
        marker.label,
        marker.x,
        marker.y,
        marker.color,
        11,
        FontWeight.w600,
        // Sits under the pin instead of over it.
        belowBy: 22,
      );
    }
  }

  @override
  bool shouldRepaint(covariant MapPainter oldDelegate) {
    return oldDelegate.camera != camera ||
        oldDelegate.showLabels != showLabels ||
        oldDelegate.fast != fast ||
        oldDelegate.palette != palette ||
        oldDelegate.markers.length != markers.length ||
        !_sameMarkers(oldDelegate.markers, markers);
  }

  static bool _sameMarkers(List<MapMarkerOverlay> a, List<MapMarkerOverlay> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].x != b[i].x ||
          a[i].y != b[i].y ||
          a[i].label != b[i].label ||
          a[i].selected != b[i].selected) {
        return false;
      }
    }
    return true;
  }
}
