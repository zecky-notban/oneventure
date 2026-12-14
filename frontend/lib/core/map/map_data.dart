import 'dart:math';
import 'dart:typed_data';

/// The blob shipped as a Flutter asset. Regenerate with:
///
/// ```
/// python tools/build_map.py map -o frontend/assets/map/ilocos_sur.stmp \
///     --bounds 120.340,17.495,120.528,17.890 --bounds-margin 0
/// ```
///
/// The bounds are what keeps the asset at the eleven municipalities the app is
/// about. Omitting them falls back to the extract's own `<bounds>`, which runs
/// ~10 km further south into Santa Maria and Ilocos Sur South.
const String kMapAssetPath = 'assets/map/ilocos_sur.stmp';

/// One drawable OSM layer (buildings, highway, water, ...).
class MapLayer {
  final String name;

  /// Ordinal of this layer in [MapData.layers]. Every feature stores this in
  /// `featureLayer`, so painting can skip foreign features without a lookup.
  final int index;

  /// Index of this layer's first feature in [MapData]'s flat feature arrays.
  final int featureOffset;
  final int featureCount;

  /// Minimum absolute zoom at which each class is drawn. Indexed by class.
  final Uint8List classMinZoom;

  MapLayer({
    required this.name,
    required this.index,
    required this.featureOffset,
    required this.featureCount,
    required this.classMinZoom,
  });

  bool get isEmpty => featureCount == 0;

  @override
  String toString() => 'MapLayer($name, $featureCount features)';
}

/// A tagged standalone point — a place, amenity, shop, peak, and so on.
///
/// oneVenture's own tourist spots are **not** in this file; they come from the
/// backend at runtime and are drawn as a separate overlay.
class MapPoi {
  final int pointIndex;

  /// Tag key, e.g. `amenity`, `place`, `historic`.
  final String kind;
  final String? label;

  const MapPoi({
    required this.pointIndex,
    required this.kind,
    this.label,
  });
}

/// Decoded contents of a `.stmp` map blob produced by `tools/build_map.py`.
///
/// Geometry lives in one shared point pool; features reference a contiguous
/// slice of it. Everything is held in typed lists rather than objects because
/// this is 425k points and 96k features — a list of small objects would cost
/// an order of magnitude more memory and build far slower.
class MapData {
  /// Geographic bounds of the extract, in degrees.
  final double minLon;
  final double minLat;
  final double maxLon;
  final double maxLat;

  /// Point coordinates, normalised to 0..1 across [minLon..maxLon] (x) and
  /// north-to-south across the Mercator-projected latitude range (y).
  final Float64List nx;
  final Float64List ny;

  /// Flat feature arrays. A feature is `[featureOffset[i], featureOffset[i]+1)`.
  final Uint8List featureClass;
  final Uint8List featureFlags;
  final Uint16List featureLabel;
  final Uint32List featureStart;
  final Uint16List featureCount;
  final int featureTotal;

  /// Per-feature bounding box, normalised, used for culling and hit testing.
  final Float32List featureMinX;
  final Float32List featureMinY;
  final Float32List featureMaxX;
  final Float32List featureMaxY;

  final List<MapLayer> layers;
  final List<MapPoi> pois;
  final List<String> strings;

  /// Which layer each feature belongs to, as an index into [layers].
  /// Precomputed because hit testing needs it per candidate.
  final Uint8List featureLayer;

  MapIndex? _index;
  List<MapPoi>? _poisByLabelPriority;

  /// Spatial index, built on first use.
  ///
  /// Lazy rather than eager so that a [MapData] which arrived over an isolate
  /// boundary can still be reconstructed — isolate transfer would otherwise
  /// deliver an object whose `late final` field had never been assigned.
  MapIndex get index => _index ??= MapIndex.build(this);

  /// Labelled POIs ordered by how much they deserve a label.
  ///
  /// [MapPainter] has a per-frame label budget and draws POIs in this order, so
  /// the order decides who gets a name. Raw blob order is whatever order
  /// Overpass emitted, which is not meaningful: in the shipped asset it put ten
  /// of the eleven municipalities at indices 0-9 and Santo Tomas — also a real
  /// municipality — at 692 of 1103, so it could never be labelled at any zoom.
  /// Ranking by kind puts every town ahead of every shop.
  ///
  /// Built once and cached; the blob does not change after decode.
  List<MapPoi> get poisByLabelPriority => _poisByLabelPriority ??= () {
        // Unlabelled POIs can never draw, so keeping them would only push the
        // labelled ones further down the list.
        final indices = <int>[
          for (var i = 0; i < pois.length; i++)
            if ((pois[i].label ?? '').isNotEmpty) i,
        ];
        // List.sort is not stable, so break ties on the original index.
        indices.sort((a, b) {
          final byRank = _labelRank(pois[a].kind)
              .compareTo(_labelRank(pois[b].kind));
          return byRank != 0 ? byRank : a.compareTo(b);
        });
        return [for (final i in indices) pois[i]];
      }();

  /// Lower sorts first, so it wins the label budget.
  static int _labelRank(String kind) => switch (kind) {
        'place' => 0,
        'historic' => 1,
        'tourism' => 2,
        'natural' => 3,
        'amenity' => 4,
        'leisure' => 5,
        'shop' => 6,
        'man_made' => 7,
        'office' => 8,
        'public_transport' => 9,
        'craft' => 10,
        _ => 11,
      };

  MapData._({
    required this.minLon,
    required this.minLat,
    required this.maxLon,
    required this.maxLat,
    required this.nx,
    required this.ny,
    required this.featureClass,
    required this.featureFlags,
    required this.featureLabel,
    required this.featureStart,
    required this.featureCount,
    required this.featureTotal,
    required this.featureMinX,
    required this.featureMinY,
    required this.featureMaxX,
    required this.featureMaxY,
    required this.layers,
    required this.pois,
    required this.strings,
    required this.featureLayer,
  });

  /// Layer name owning a feature index.
  String layerNameOf(int feature) => layers[featureLayer[feature]].name;

  /// Minimum zoom at which a feature's class is drawn.
  int minZoomOf(int feature) {
    final layer = layers[featureLayer[feature]];
    final cls = featureClass[feature];
    return cls < layer.classMinZoom.length ? layer.classMinZoom[cls] : 0;
  }

  bool get isEmpty => featureTotal == 0;

  int get pointCount => nx.length;

  static const int _intMax = 0x7FFFFFFF;

  /// True when the feature is a closed ring (drawn as a filled area).
  bool featureIsArea(int i) => featureFlags[i] & 0x01 != 0;

  bool featureHasLabel(int i) => featureFlags[i] & 0x02 != 0;

  String? featureLabelText(int i) {
    final idx = featureLabel[i];
    if (idx == 0xFFFF || idx >= strings.length) return null;
    final text = strings[idx];
    return text.isEmpty ? null : text;
  }

  /// True when the feature carries a usable `name` tag.
  ///
  /// This is the "registered" predicate. The extract holds ~90k building
  /// footprints but only a handful have a name, and an unnamed footprint has
  /// nothing to show or say — so oneVenture neither draws it nor lets the user
  /// select it.
  bool featureIsRegistered(int i) =>
      featureHasLabel(i) && featureLabelText(i) != null;

  String poiLabel(MapPoi poi) => poi.label ?? '';

  MapLayer? layerNamed(String name) {
    for (final l in layers) {
      if (l.name == name) return l;
    }
    return null;
  }

  // ---------------------------------------------------------------- parsing

  /// Decodes a blob produced by `tools/build_map.py`.
  ///
  /// Throws [FormatException] on a bad magic number, an unsupported version, or
  /// a truncated buffer, rather than returning a half-built map.
  static MapData parse(Uint8List bytes) {
    final r = _Reader(bytes);

    if (bytes.length < 5) {
      throw const FormatException('map blob too short');
    }
    final magic = r.bytes[0] | (r.bytes[1] << 8) |
        (r.bytes[2] << 16) | (r.bytes[3] << 24);
    if (magic != 0x504D5453) {
      // 'STMP' little-endian
      throw FormatException('bad magic 0x${magic.toRadixString(16)}');
    }
    r.pos = 4;

    final version = r.u8();
    if (version != 1) {
      throw FormatException('unsupported map version $version');
    }

    final minLon = r.f64();
    final minLat = r.f64();
    final maxLon = r.f64();
    final maxLat = r.f64();

    final stringCount = r.u32();
    final strings = List<String>.filled(stringCount, '');
    for (var i = 0; i < stringCount; i++) {
      final len = r.u16();
      strings[i] = String.fromCharCodes(r.bytes, r.pos, r.pos + len);
      r.pos += len;
    }

    // Features are written layer by layer and contiguously, so each layer is a
    // range into the flat arrays below.
    final layerCount = r.u8();
    final layerNames = <String>[];
    final layerOffsets = <int>[];
    final layerCounts = <int>[];
    final layerZooms = <Uint8List>[];

    var totalFeatures = 0;
    // First pass over the feature section just to size the flat arrays. The
    // section is walked twice: once to count, once to fill. Both passes are
    // cheap next to the point pool.
    final featureStart = r.pos;
    for (var l = 0; l < layerCount; l++) {
      final nameIdx = r.u16();
      final count = r.u32();
      final classCount = r.u8();
      final zooms = Uint8List(classCount);
      for (var c = 0; c < classCount; c++) {
        zooms[c] = r.u8();
      }
      layerNames.add(nameIdx < strings.length ? strings[nameIdx] : 'layer$l');
      layerOffsets.add(totalFeatures);
      layerCounts.add(count);
      layerZooms.add(zooms);
      totalFeatures += count;
      for (var f = 0; f < count; f++) {
        r.pos += 4; // class, flags, label
        r.varint();
        r.varint();
      }
    }
    final featureEnd = r.pos;

    final featureClass = Uint8List(totalFeatures);
    final featureFlags = Uint8List(totalFeatures);
    final featureLabel = Uint16List(totalFeatures);
    final featureStartIdx = Uint32List(totalFeatures);
    final featurePtCount = Uint16List(totalFeatures);
    final featureLayer = Uint8List(totalFeatures);

    r.pos = featureStart;
    var w = 0;
    for (var l = 0; l < layerCount; l++) {
      final count = layerCounts[l];
      r.pos += 2; // nameStrIdx
      r.pos += 4; // featureCount
      final classCount = r.u8();
      r.pos += classCount;
      for (var f = 0; f < count; f++) {
        featureClass[w] = r.u8();
        featureFlags[w] = r.u8();
        featureLabel[w] = r.u16();
        final pc = r.varint();
        featureStartIdx[w] = r.varint();
        if (pc > 0xFFFF) {
          throw FormatException('feature $w has $pc points (max 65535)');
        }
        featurePtCount[w] = pc;
        featureLayer[w] = l;
        w++;
      }
    }
    r.pos = featureEnd;

    // Point pool: zigzag varint deltas, accumulated.
    final pointCount = r.u32();
    final rawX = Int32List(pointCount);
    final rawY = Int32List(pointCount);
    var px = 0;
    var py = 0;
    for (var i = 0; i < pointCount; i++) {
      px += _zigzagDecode(r.varint());
      py += _zigzagDecode(r.varint());
      rawX[i] = px;
      rawY[i] = py;
    }

    // Normalise once, so painting never does per-point arithmetic.
    final scale = 1.0 / (2 * _intMax);
    final nx = Float64List(pointCount);
    final ny = Float64List(pointCount);
    for (var i = 0; i < pointCount; i++) {
      nx[i] = (rawX[i] + _intMax) * scale;
      ny[i] = (rawY[i] + _intMax) * scale;
    }

    // Points of interest.
    final poiCount = r.u32();
    final pois = <MapPoi>[];
    for (var i = 0; i < poiCount; i++) {
      final pointIndex = r.varint();
      final classIdx = r.u8();
      final labelIdx = r.u16();
      pois.add(MapPoi(
        pointIndex: pointIndex,
        kind: classIdx < strings.length ? strings[classIdx] : 'poi',
        label: labelIdx != 0xFFFF && labelIdx < strings.length
            ? strings[labelIdx]
            : null,
      ));
    }

    if (r.pos != r.bytes.length) {
      throw FormatException(
        'trailing bytes: consumed ${r.pos} of ${r.bytes.length}',
      );
    }

    final data = MapData._(
      minLon: minLon,
      minLat: minLat,
      maxLon: maxLon,
      maxLat: maxLat,
      nx: nx,
      ny: ny,
      featureClass: featureClass,
      featureFlags: featureFlags,
      featureLabel: featureLabel,
      featureStart: featureStartIdx,
      featureCount: featurePtCount,
      featureTotal: totalFeatures,
      featureMinX: Float32List(totalFeatures),
      featureMinY: Float32List(totalFeatures),
      featureMaxX: Float32List(totalFeatures),
      featureMaxY: Float32List(totalFeatures),
      layers: [
        for (var l = 0; l < layerCount; l++)
          MapLayer(
            name: layerNames[l],
            index: l,
            featureOffset: layerOffsets[l],
            featureCount: layerCounts[l],
            classMinZoom: layerZooms[l],
          ),
      ],
      pois: pois,
      strings: strings,
      featureLayer: featureLayer,
    );
    data._computeBounds();
    return data;
  }

  void _computeBounds() {
    for (var i = 0; i < featureTotal; i++) {
      final start = featureStart[i];
      var minX = double.infinity;
      var minY = double.infinity;
      var maxX = -double.infinity;
      var maxY = -double.infinity;
      for (var p = 0; p < featureCount[i]; p++) {
        final j = start + p;
        final x = nx[j];
        final y = ny[j];
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
      featureMinX[i] = minX;
      featureMinY[i] = minY;
      featureMaxX[i] = maxX;
      featureMaxY[i] = maxY;
    }
  }

  static int _zigzagDecode(int u) => (u >> 1) ^ -(u & 1);

  // ------------------------------------------------------- geo conversions

  /// Mercator y in metres for a latitude, matching the projection the blob was
  /// built with.
  static double mercatorY(double lat) {
    final clamped = lat.clamp(-85.05112878, 85.05112878).toDouble();
    return log(tan(pi / 4 + clamped * pi / 180.0 / 2)) * 6378137.0;
  }

  /// Normalised 0..1 x back to longitude.
  double toLon(double nx) => minLon + nx * (maxLon - minLon);

  /// Normalised 0..1 y back to latitude in degrees, undoing the Mercator
  /// projection. The inverse of [mercatorY] yields radians, hence the
  /// conversion.
  double toLat(double ny) {
    const earthRadius = 6378137.0;
    final spanY = mercatorY(maxLat) - mercatorY(minLat);
    final my = mercatorY(maxLat) - ny * spanY;
    return (2 * atan(exp(my / earthRadius)) - pi / 2) * 180 / pi;
  }

  /// Longitude to normalised 0..1 x.
  double nxForLon(double lon) =>
      ((lon - minLon) / (maxLon - minLon)).clamp(0.0, 1.0);

  /// Latitude to normalised 0..1 y (0 at the northern edge).
  double nyForLat(double lat) {
    final top = mercatorY(maxLat);
    final span = top - mercatorY(minLat);
    if (span <= 0) return 0.0;
    return ((top - mercatorY(lat)) / span).clamp(0.0, 1.0);
  }
}

/// Uniform-grid spatial index over the feature bounding boxes.
///
/// Two jobs, both of which need to avoid touching all 96k features on every
/// frame or every tap: finding what is visible, and finding what was tapped.
class MapIndex {
  final MapData data;

  /// Cells per axis.
  final int cells;

  /// CSR layout: feature indices sorted by cell, with [cellStart] offsets.
  final Uint32List cellStart;
  final Uint32List cellItems;

  /// Reused between queries to dedupe features spanning several cells.
  final Uint32List seenStamp;
  int _stamp = 0;

  MapIndex._(this.data, this.cells, this.cellStart, this.cellItems, this.seenStamp);

  static MapIndex build(MapData data, {int cells = 96}) {
    final n = data.featureTotal;
    final totalCells = cells * cells;
    final counts = Uint32List(totalCells);

    // Pass 1: how many features touch each cell.
    for (var i = 0; i < n; i++) {
      final x0 = _cellOf(data.featureMinX[i], cells);
      final x1 = _cellOf(data.featureMaxX[i], cells);
      final y0 = _cellOf(data.featureMinY[i], cells);
      final y1 = _cellOf(data.featureMaxY[i], cells);
      for (var y = y0; y <= y1; y++) {
        final row = y * cells;
        for (var x = x0; x <= x1; x++) {
          counts[row + x]++;
        }
      }
    }

    final cellStart = Uint32List(totalCells + 1);
    for (var c = 0; c < totalCells; c++) {
      cellStart[c + 1] = cellStart[c] + counts[c];
    }
    final cellItems = Uint32List(cellStart[totalCells]);
    final cursor = Uint32List(totalCells)..setRange(0, totalCells, cellStart);

    // Pass 2: fill.
    for (var i = 0; i < n; i++) {
      final x0 = _cellOf(data.featureMinX[i], cells);
      final x1 = _cellOf(data.featureMaxX[i], cells);
      final y0 = _cellOf(data.featureMinY[i], cells);
      final y1 = _cellOf(data.featureMaxY[i], cells);
      for (var y = y0; y <= y1; y++) {
        final row = y * cells;
        for (var x = x0; x <= x1; x++) {
          cellItems[cursor[row + x]++] = i;
        }
      }
    }

    return MapIndex._(data, cells, cellStart, cellItems, Uint32List(n));
  }

  static int _cellOf(double v, int cells) {
    final c = (v * cells).floor();
    return c.clamp(0, cells - 1);
  }

  /// Invokes [visit] once per feature whose bounding box overlaps the given
  /// normalised rect. Features are not filtered further, so callers should
  /// still check the precise rect if they need exactness.
  ///
  /// When [layerIndex] is given, features belonging to any other layer are
  /// skipped. Painting always passes it: without it every one of the six layer
  /// painters would walk — and trace into a path — the entire viewport,
  /// buildings included, six times over.
  void forEachInRect(
    double minX,
    double minY,
    double maxX,
    double maxY,
    void Function(int featureIndex) visit, {
    int? layerIndex,
  }) {
    if (minX > maxX) {
      final t = minX;
      minX = maxX;
      maxX = t;
    }
    if (minY > maxY) {
      final t = minY;
      minY = maxY;
      maxY = t;
    }
    if (maxX < 0 || minX > 1 || maxY < 0 || minY > 1) return;

    final stamp = ++_stamp;
    final x0 = _cellOf(minX, cells);
    final x1 = _cellOf(maxX, cells);
    final y0 = _cellOf(minY, cells);
    final y1 = _cellOf(maxY, cells);
    final featureLayer = data.featureLayer;

    for (var y = y0; y <= y1; y++) {
      final row = y * cells;
      for (var x = x0; x <= x1; x++) {
        final c = row + x;
        for (var k = cellStart[c]; k < cellStart[c + 1]; k++) {
          final f = cellItems[k];
          if (seenStamp[f] == stamp) continue;
          seenStamp[f] = stamp;
          if (layerIndex != null && featureLayer[f] != layerIndex) continue;
          if (data.featureMaxX[f] < minX ||
              data.featureMinX[f] > maxX ||
              data.featureMaxY[f] < minY ||
              data.featureMinY[f] > maxY) {
            continue;
          }
          visit(f);
        }
      }
    }
  }
}

// ------------------------------------------------------------------ helpers

/// Minimal LEB128 reader over a [Uint8List].
class _Reader {
  final Uint8List bytes;
  int pos = 0;

  _Reader(this.bytes);

  int u8() => bytes[pos++];

  int u16() {
    final v = bytes[pos] | (bytes[pos + 1] << 8);
    pos += 2;
    return v;
  }

  int u32() {
    final v = (bytes[pos] & 0xFF) |
        ((bytes[pos + 1] & 0xFF) << 8) |
        ((bytes[pos + 2] & 0xFF) << 16) |
        ((bytes[pos + 3] & 0xFF) << 24);
    pos += 4;
    return v;
  }

  double f64() {
    final b = ByteData.view(
      bytes.buffer,
      bytes.offsetInBytes + pos,
      8,
    );
    pos += 8;
    return b.getFloat64(0, Endian.little);
  }

  int varint() {
    var result = 0;
    var shift = 0;
    while (true) {
      final byte = bytes[pos++];
      result |= (byte & 0x7F) << shift;
      if (byte & 0x80 == 0) return result;
      shift += 7;
      if (shift > 63) {
        throw const FormatException('varint longer than 64 bits');
      }
    }
  }
}
