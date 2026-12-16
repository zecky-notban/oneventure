import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/map/district_bounds.dart';
import 'package:oneventure/core/map/map_camera.dart';
import 'package:oneventure/core/map/map_data.dart';
import 'package:oneventure/core/map/map_painter.dart';
import 'package:oneventure/core/map/map_style.dart';
import 'package:oneventure/core/map/smart_map.dart';
import 'fake_fixtures.dart';
import 'package:oneventure/features/track/route_map_card.dart';

/// Exercises the real generated blob rather than a synthetic fixture, so a
/// regression in `tools/build_map.py` shows up here.
///
/// Skipped (not failed) when the asset is absent, so the suite still runs on a
/// clean checkout.
MapData? _loadRealMap() {
  final file = File('assets/map/ilocos_sur.stmp');
  if (!file.existsSync()) return null;
  return MapData.parse(file.readAsBytesSync());
}

/// The exact rebuild command the asset is produced by. Kept next to the tests
/// that depend on the clip box so the two cannot drift apart.
const String kRebuildCommand =
    'python tools/build_map.py map -o assets/map/ilocos_sur.stmp '
    '--bounds 120.340,17.495,120.528,17.890 --bounds-margin 0';

void main() {
  group('MapData.parse — real generated blob', () {
    late MapData map;

    setUpAll(() {
      final loaded = _loadRealMap();
      if (loaded == null) {
        fail(
          'assets/map/ilocos_sur.stmp missing. Run:\n'
          '  python ../tools/build_map.py ../map -o assets/map/ilocos_sur.stmp \\\n'
          '      --bounds 120.340,17.495,120.528,17.890 --bounds-margin 0',
        );
      }
      map = loaded;
    });

    test('covers exactly the municipalities the app is about', () {
      // The raw extract spans the whole Philippines and its declared <bounds>
      // reach ~10 km further south than oneVenture needs, into Santa Maria and
      // Ilocos Sur South. The asset is built with an explicit clip box so that
      // area costs nothing. These are the numbers that box must produce.
      expect(map.minLon, closeTo(120.340, 0.0005));
      expect(map.maxLon, closeTo(120.528, 0.0005));
      expect(map.minLat, closeTo(17.495, 0.0005));
      expect(map.maxLat, closeTo(17.890, 0.0005));
    });

    test('the kept municipalities are all present', () {
      final placeNames = {
        for (final p in map.pois)
          if (p.kind == 'place') map.poiLabel(p): map.toLat(map.ny[p.pointIndex]),
      };
      for (final town in [
        'Sinait',
        'Cabugao',
        'San Juan',
        'Magsingal',
        'San Vicente',
        'Santo Domingo',
        'San Ildefonso',
        'Bantay',
        'Vigan',
        'Caoayan',
      ]) {
        expect(placeNames.containsKey(town), isTrue,
            reason: '$town was clipped out of the map');
      }
    });

    test('the municipalities outside the app stay out', () {
      // Everything south of the clip line: Ilocos Sur South and the northern
      // edge of the 3rd district. The box genuinely excludes these, so they
      // must not creep back if the bounds are ever loosened by accident.
      final labels = {
        for (final p in map.pois)
          if (p.kind == 'place') map.poiLabel(p),
      };
      for (final outOfScope in [
        'Candon',
        'Santa Maria',
        'Tubao',
        'Piat',
        'Pudtol',
        'Alcala',
        'Narvacan',
        'Bantog',
        'Salcedo',
      ]) {
        expect(labels.contains(outOfScope), isFalse,
            reason: '$outOfScope is outside the clip box');
      }
    });

    test('the clip box cannot reach an inland enclave', () {
      // Known gap, recorded so it is not a surprise later. Santo Tomas is a
      // real municipality sitting inside the rectangle, bordered on every side
      // by towns the app does want (San Ildefonso, Magsingal, Bantay). The raw
      // extract carries no admin boundaries -- 4 ways, 0 multipolygons -- so
      // nothing can cut it out without polygon clipping. Until then it stays.
      final labels = {
        for (final p in map.pois)
          if (p.kind == 'place') map.poiLabel(p),
      };
      expect(labels.contains('Santo Tomas'), isTrue);
    });

    test('has the expected layers with non-empty geometry', () {
      final names = map.layers.map((l) => l.name).toList();
      expect(names, [
        'landuse',
        'green',
        'water',
        'building',
        'waterway',
        'highway',
      ]);
      for (final layer in map.layers) {
        expect(layer.featureCount, greaterThan(0), reason: layer.name);
      }
      final buildings = map.layerNamed('building')!;
      expect(buildings.featureCount, greaterThan(100));
      final roads = map.layerNamed('highway')!;
      expect(roads.featureCount, greaterThan(3000));
    });

    test('the asset only carries registered buildings', () {
      // `build_map.py --building-filter named` drops the ~90k unnamed OSM
      // footprints at build time. If that filter ever stops being applied the
      // asset grows ~7x and every pan pays for features nobody can select, so
      // assert the ceiling as well as the rule.
      final buildings = map.layerNamed('building')!;
      expect(buildings.featureCount, lessThan(2000));
      for (var i = buildings.featureOffset;
          i < buildings.featureOffset + buildings.featureCount;
          i++) {
        expect(map.featureIsRegistered(i), isTrue,
            reason: 'building ${i - buildings.featureOffset} has no name');
      }
    });

    test('unregistered footprints are kept out of the whole asset', () {
      // The painter and hit tester both gate on this, but the point is that
      // nothing unnamed should reach the device at all.
      var registered = 0;
      for (var i = 0; i < map.featureTotal; i++) {
        if (map.featureIsRegistered(i)) registered++;
      }
      expect(registered, lessThan(map.featureTotal));
      expect(map.featureTotal, lessThan(20000));
    });

    test('layer index round-trips through featureLayer', () {
      for (var i = 0; i < map.featureTotal; i++) {
        expect(map.featureLayer[i], inInclusiveRange(0, map.layers.length - 1));
        expect(map.layers[map.featureLayer[i]].name, map.layerNameOf(i));
      }
      for (final layer in map.layers) {
        expect(map.layers[layer.index], same(layer));
      }
    });

    test('every coordinate normalises into 0..1', () {
      for (var i = 0; i < map.pointCount; i++) {
        expect(map.nx[i], inInclusiveRange(0.0, 1.0), reason: 'x at $i');
        expect(map.ny[i], inInclusiveRange(0.0, 1.0), reason: 'y at $i');
      }
    });

    test('feature geometry stays inside the pool', () {
      for (var i = 0; i < map.featureTotal; i++) {
        final start = map.featureStart[i];
        expect(start + map.featureCount[i], lessThanOrEqualTo(map.pointCount));
        expect(map.featureCount[i], greaterThanOrEqualTo(2));
      }
    });

    test('bounding boxes are ordered and non-empty', () {
      for (var i = 0; i < map.featureTotal; i++) {
        expect(map.featureMinX[i], lessThanOrEqualTo(map.featureMaxX[i]));
        expect(map.featureMinY[i], lessThanOrEqualTo(map.featureMaxY[i]));
        expect(map.featureMinX[i], greaterThanOrEqualTo(0.0));
        expect(map.featureMaxX[i], lessThanOrEqualTo(1.0));
      }
    });

    test('pois sit inside the district bounds', () {
      expect(map.pois, isNotEmpty);
      for (final poi in map.pois) {
        final lon = map.toLon(map.nx[poi.pointIndex]);
        final lat = map.toLat(map.ny[poi.pointIndex]);
        expect(lon, inInclusiveRange(120.34, 120.53), reason: map.poiLabel(poi));
        expect(lat, inInclusiveRange(17.495, 17.89), reason: map.poiLabel(poi));
      }
    });

    test('latitude projection round-trips', () {
      // Guards the Mercator inversion, which is where a y-flip bug would hide.
      // All three latitudes must be inside the clip box, since `nyForLat`
      // clamps out-of-range input and would silently defeat the check.
      for (final lat in [17.52, 17.5744, 17.85]) {
        final ny = map.nyForLat(lat);
        expect(map.toLat(ny), closeTo(lat, 0.0005));
      }
      for (final lon in [120.36, 120.45]) {
        expect(map.toLon(map.nxForLon(lon)), closeTo(lon, 0.0005));
      }
    });

    test('spatial index returns every feature whose box overlaps a rect', () {
      final index = MapIndex.build(map, cells: 32);
      // A rect covering the whole map must return every feature exactly once.
      final seen = <int>{};
      index.forEachInRect(0, 0, 1, 1, seen.add);
      expect(seen.length, map.featureTotal);

      // A tiny rect must return far fewer, and only genuine overlaps.
      final near = <int>{};
      index.forEachInRect(0.5, 0.5, 0.55, 0.55, near.add);
      expect(near.length, lessThan(map.featureTotal));
      for (final f in near) {
        expect(map.featureMaxX[f], greaterThanOrEqualTo(0.5));
        expect(map.featureMinX[f], lessThanOrEqualTo(0.55));
      }
    });

    test('forEachInRect can be scoped to one layer', () {
      // Regression guard: each of the six layer painters issues its own query,
      // so an unfiltered query made every painter walk and trace the whole
      // viewport — which is what made roads stroke every building in frame.
      final index = MapIndex.build(map, cells: 32);
      final unfiltered = <int>{};
      index.forEachInRect(0, 0, 1, 1, unfiltered.add);

      final counts = <String, int>{};
      for (final layer in map.layers) {
        final scoped = <int>{};
        index.forEachInRect(0, 0, 1, 1, scoped.add, layerIndex: layer.index);
        counts[layer.name] = scoped.length;
        expect(scoped.length, layer.featureCount, reason: layer.name);
        for (final f in scoped) {
          expect(map.layers[map.featureLayer[f]].name, layer.name);
        }
      }

      // The per-layer queries must partition the map, not overlap it.
      final sum = counts.values.fold(0, (a, b) => a + b);
      expect(sum, unfiltered.length);
    });

    test('min zoom is set per class so the district view is not blank', () {
      // The "fit whole district" zoom is around 8.6; layers must be visible
      // there or the overview renders empty.
      for (final name in ['landuse', 'green', 'water']) {
        final layer = map.layerNamed(name)!;
        expect(layer.classMinZoom.first, lessThanOrEqualTo(9));
      }
      final roads = map.layerNamed('highway')!;
      expect(roads.classMinZoom[1], lessThanOrEqualTo(9), reason: 'trunk');
      // Buildings stay off until street level, for frame rate.
      expect(map.layerNamed('building')!.classMinZoom.first, greaterThanOrEqualTo(13));
    });

    test('decodes in reasonable time', () {
      final sw = Stopwatch()..start();
      MapData.parse(File('assets/map/ilocos_sur.stmp').readAsBytesSync());
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(8000));
    });
  });

  group('MapData.parse — malformed input', () {
    test('rejects a bad magic number', () {
      final bytes = Uint8List.fromList(List<int>.filled(16, 0));
      expect(() => MapData.parse(bytes), throwsFormatException);
    });

    test('rejects a truncated buffer', () {
      final good = File('assets/map/ilocos_sur.stmp');
      if (!good.existsSync()) return;
      final bytes = good.readAsBytesSync();
      expect(
        () => MapData.parse(bytes.sublist(0, 40)),
        throwsA(anyOf(isA<FormatException>(), isA<RangeError>())),
      );
    });
  });

  group('MapPainter actually draws the map', () {
    late MapData map;

    setUpAll(() {
      final loaded = _loadRealMap();
      if (loaded == null) {
        fail('assets/map/ilocos_sur.stmp missing; run:\n  $kRebuildCommand');
      }
      map = loaded;
    });

    /// Paints one frame offscreen and returns the painter's own counters.
    ///
    /// Counting drawn features is the only way to catch the whole family of
    /// "the map is blank" bugs — a bad layer index, a clip box that misses the
    /// data, a zoom gate that never opens — none of which throw an exception
    /// for a widget test to notice.
    MapPaintStats? paintFrame(MapCamera camera, {bool fast = false}) {
      final recorder = ui.PictureRecorder();
      MapPaintStats? stats;
      MapPainter(
        data: map,
        camera: camera,
        fast: fast,
        onStats: (s) => stats = s,
      ).paint(ui.Canvas(recorder), const Size(390, 700));
      recorder.endRecording().dispose();
      return stats;
    }

    MapCamera cameraAt(double lon, double lat, double zoom) => MapCamera(
          centerX: map.nxForLon(lon),
          centerY: map.nyForLat(lat),
          scale: math.pow(2.0, zoom).toDouble(),
        );

    test('the district overview is not blank', () {
      final stats = paintFrame(cameraAt(120.43, 17.69, 9))!;
      expect(stats.visited, greaterThan(0));
      expect(stats.drawn, greaterThan(0));
      expect(stats.drawCalls, greaterThan(0));
    });

    test('Vigan street level draws roads', () {
      final stats = paintFrame(cameraAt(120.3875, 17.5754, 14.5))!;
      expect(stats.visited, greaterThan(100),
          reason: 'nothing in view over Vigan — check the clip box');
      expect(stats.drawn, greaterThan(50), reason: 'no geometry traced');
    });

    test('every zoom band paints, and gesture frames paint less', () {
      for (var zoom = MapCamera.minZoom;
          zoom <= MapCamera.maxZoom;
          zoom += 1.0) {
        final full = paintFrame(cameraAt(120.42, 17.70, zoom))!;
        expect(full.drawn, greaterThan(0), reason: 'blank at zoom $zoom');
        final fast = paintFrame(cameraAt(120.42, 17.70, zoom), fast: true)!;
        expect(fast.drawn, greaterThan(0), reason: 'blank at zoom $zoom (fast)');
        expect(fast.drawCalls, lessThanOrEqualTo(full.drawCalls),
            reason: 'fast mode should not add draw calls at zoom $zoom');
      }
    });

    test('no zoom the user can reach is blank', () {
      // The layer gates are baked in by build_map.py and the lowest is Z_AREA
      // = 8. If minZoom ever drops below that, a pinch-out shows bare backdrop.
      expect(MapCamera.minZoom, greaterThanOrEqualTo(8.0));
      final lowestGate = map.layers
          .expand((l) => l.classMinZoom)
          .fold<int>(99, (a, b) => a < b ? a : b);
      expect(MapCamera.minZoom, greaterThanOrEqualTo(lowestGate.toDouble()));
    });

    test('every municipality is reachable inside the label budget', () {
      // The bug this guards: labels were drawn in blob order until the budget
      // ran out, and blob order is Overpass emission order. Ten of the eleven
      // municipalities sat at POI indices 0-9, so they got labelled by luck,
      // while Santo Tomas sat at 692 of 1103 and could never be labelled at
      // any zoom. Ranking by kind must put every town ahead of every shop.
      final byPriority = map.poisByLabelPriority;
      expect(byPriority.length, lessThan(map.pois.length),
          reason: 'unlabelled POIs should be dropped from the list');

      const municipalities = [
        'Sinait',
        'Cabugao',
        'San Juan',
        'Magsingal',
        'Santo Domingo',
        'San Ildefonso',
        'San Vicente',
        'Bantay',
        'Vigan',
        'Caoayan',
        'Santo Tomas',
      ];
      final ranks = <String, int>{};
      for (var i = 0; i < byPriority.length; i++) {
        ranks.putIfAbsent(byPriority[i].label!, () => i);
      }

      // Where the first non-place label sits. Everything a municipality is up
      // against is what matters here: the per-frame budget only counts POIs
      // actually in view, so off-screen entries cost nothing and the guarantee
      // that holds at any zoom is rank order, not an absolute index.
      final kinds = [for (final poi in byPriority) poi.kind];
      final firstNonPlace = kinds.indexWhere((k) => k != 'place');
      expect(firstNonPlace, isNot(-1));

      for (final town in municipalities) {
        final rank = ranks[town];
        expect(rank, isNotNull, reason: '$town is not a labelled POI');
        expect(rank, lessThan(firstNonPlace),
            reason: '$town is outranked by a non-place POI at $rank');
      }

      expect(firstNonPlace, greaterThanOrEqualTo(municipalities.length),
          reason: 'every municipality must outrank every other kind');
    });

    test('the route framing lands on the route', () {
      // Regression guard. The Track card used to open on a hardcoded normalised
      // centre of (0.52, 0.62). That is only meaningful for one clip box: with
      // the district bounds in force it resolved to 120.4378 E, 17.6452 N — a
      // mountainside east of San Ildefonso, with no route and no town on it.
      // Framing is now solved from the waypoint coordinates.
      final inBounds = fakeSeedDestinations
          .where((d) => DistrictBounds.contains(d.latitude, d.longitude))
          .toList();
      expect(inBounds, isNotEmpty,
          reason: 'no destination is inside the district');

      final camera = RouteMapCard.cameraFor(inBounds);
      expect(camera.zoom, inInclusiveRange(
        DistrictBounds.minZoom,
        DistrictBounds.maxZoom,
      ));

      // The centre must be the midpoint of the framed stops, not a round
      // number somebody typed in.
      var minLat = inBounds.first.latitude;
      var maxLat = minLat;
      var minLon = inBounds.first.longitude;
      var maxLon = minLon;
      for (final d in inBounds) {
        minLat = d.latitude < minLat ? d.latitude : minLat;
        maxLat = d.latitude > maxLat ? d.latitude : maxLat;
        minLon = d.longitude < minLon ? d.longitude : minLon;
        maxLon = d.longitude > maxLon ? d.longitude : maxLon;
      }
      expect(camera.latitude, closeTo((minLat + maxLat) / 2, 1e-6));
      expect(camera.longitude, closeTo((minLon + maxLon) / 2, 1e-6));
      expect(DistrictBounds.contains(camera.latitude, camera.longitude), isTrue,
          reason: 'the camera must open inside the district lock');
    });

    test('every seeded curated place is inside the camera lock', () {
      // The backend refuses to store a place outside the bounds; this is the
      // same rule on the client side, so a bad row cannot frame off-map.
      expect(DistrictBounds.contains(17.5754, 120.3875), isTrue); // Vigan
      expect(DistrictBounds.contains(14.5995, 120.9842), isFalse); // Manila
      expect(DistrictBounds.contains(17.4930, 120.4600), isFalse); // Santa
    });
  });

  group('SmartTourMap paints without error', () {
    late MapData map;

    setUpAll(() {
      final loaded = _loadRealMap();
      if (loaded == null) {
        fail('assets/map/ilocos_sur.stmp missing; run:\n  $kRebuildCommand');
      }
      map = loaded;
      // Force the spatial index to build, which is what we want exercised.
      map.index;
    });

    testWidgets('renders at every zoom band', (tester) async {
      tester.view.physicalSize = const ui.Size(390, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // One pump per zoom so the painter is re-invoked with a different camera.
      // Catches the classic "path built with the wrong transform" class of bug.
      for (final zoom in [7.0, 9.0, 11.0, 13.0, 14.5, 16.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SmartTourMap(
                data: map,
                initialCamera: MapCamera(
                  centerX: 0.52,
                  centerY: 0.62,
                  scale: math.pow(2.0, zoom).toDouble(),
                ),
                markers: const [
                  MapMarkerOverlay(x: 0.5, y: 0.5, label: 'Vigan'),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'zoom $zoom');
      }
    });

    testWidgets('renders with no markers and labels off', (tester) async {
      tester.view.physicalSize = const ui.Size(390, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SmartTourMap(data: map, showLabels: false),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('MapStyle.roadWidth', () {
    late MapData map;

    setUpAll(() {
      final loaded = _loadRealMap();
      if (loaded == null) {
        fail('assets/map/ilocos_sur.stmp missing; run:\n  $kRebuildCommand');
      }
      map = loaded;
    });

    test('every class is wide enough to be seen at every zoom it draws at', () {
      // The old taper drove every class to 0.5x its base from zoom 12 up, so a
      // residential street rendered at 0.75 px and a footpath at 0.6 px — under
      // the threshold where anti-aliasing turns a stroke into a grey smear.
      // That is what made the road network read as "no roads at all".
      final zooms = map.layerNamed('highway')!.classMinZoom;
      for (var cls = 0; cls < MapPalette.light.roadColors.length; cls++) {
        final minZoom = zooms[cls].toDouble();
        for (var zoom = minZoom; zoom <= MapCamera.maxZoom; zoom += 0.5) {
          expect(MapStyle.roadWidth(cls, zoom), greaterThanOrEqualTo(1.0),
              reason: 'class $cls at zoom $zoom');
        }
      }
    });

    test('roads widen as you zoom in, not the other way round', () {
      final zooms = map.layerNamed('highway')!.classMinZoom;
      for (var cls = 0; cls < MapPalette.light.roadColors.length; cls++) {
        var previous = 0.0;
        for (var zoom = zooms[cls].toDouble();
            zoom <= MapCamera.maxZoom;
            zoom += 1.0) {
          final width = MapStyle.roadWidth(cls, zoom);
          expect(width, greaterThan(previous), reason: 'class $cls at $zoom');
          previous = width;
        }
      }
    });

    test('the hierarchy is preserved and casings sit outside the road', () {
      for (var zoom = 9.0; zoom <= MapCamera.maxZoom; zoom += 1.0) {
        var previous = double.infinity;
        for (var cls = 0; cls < MapPalette.light.roadColors.length; cls++) {
          final width = MapStyle.roadWidth(cls, zoom);
          expect(width, lessThanOrEqualTo(previous), reason: 'class $cls');
          previous = width;
          expect(MapStyle.roadCasingWidth(cls, zoom), greaterThan(width));
          final casing = MapStyle.roadCasing(MapPalette.light, cls);
          // Darker, but still a shade of its road rather than pure black: a
          // black casing reads as a gap in the network rather than an edge.
          expect(casing.computeLuminance(),
              lessThan(MapPalette.light.roadColors[cls].computeLuminance()));
          expect(casing.computeLuminance(), greaterThan(0.0));
          expect(casing.b, greaterThan(casing.r),
              reason: 'casing of class $cls should stay cool');
        }
      }
    });
  });

  group('MapCamera', () {
    const size = Size(390, 300);

    test('zoomToFit shows the whole map width', () {
      for (final viewport in [const Size(390, 300), const Size(390, 844)]) {
        final zoom = MapCamera.zoomToFit(viewport);
        final scale = math.pow(2.0, zoom).toDouble();
        // Visible world width must be at least 1.0, i.e. the whole district is
        // on screen horizontally on any phone shape.
        expect(
          viewport.width / scale,
          greaterThanOrEqualTo(1.0),
          reason: 'viewport $viewport',
        );
        expect(zoom, greaterThanOrEqualTo(MapCamera.minZoom));
      }
    });

    test('screen/world conversions are inverses', () {
      const camera = MapCamera(centerX: 0.42, centerY: 0.61, scale: 1024);
      const world = Offset(0.5, 0.55);
      final back = camera.toWorld(camera.toScreen(world.dx, world.dy, size), size);
      expect(back.dx, closeTo(world.dx, 1e-9));
      expect(back.dy, closeTo(world.dy, 1e-9));
    });

    test('visibleRect contains the viewport centre and scales with zoom', () {
      const wide = MapCamera(centerX: 0.5, centerY: 0.5, scale: 256);
      final wideRect = wide.visibleRect(size);
      const tight = MapCamera(centerX: 0.5, centerY: 0.5, scale: 4096);
      final tightRect = tight.visibleRect(size);
      expect(wideRect.width, greaterThan(tightRect.width));
      expect(wideRect.width, greaterThan(wideRect.height / 10));
    });

    test('clampTo holds scale inside the legal zoom band', () {
      const tooFarIn = MapCamera(centerX: 0.5, centerY: 0.5, scale: 1e12);
      final clamped = tooFarIn.clampTo(size);
      expect(clamped.zoom, lessThanOrEqualTo(MapCamera.maxZoom));

      const tooFarOut = MapCamera(centerX: 0.5, centerY: 0.5, scale: 1e-9);
      expect(tooFarOut.clampTo(size).zoom,
          greaterThanOrEqualTo(MapCamera.minZoom));
    });

    test('zoomAround keeps the focal world point fixed', () {
      const camera = MapCamera(centerX: 0.5, centerY: 0.5, scale: 512);
      const focal = Offset(120, 90);
      final before = camera.toWorld(focal, size);
      final zoomed = camera.zoomAround(focal, size, 2.0);
      final after = zoomed.toWorld(focal, size);
      expect(after.dx, closeTo(before.dx, 1e-6));
      expect(after.dy, closeTo(before.dy, 1e-6));
      expect(zoomed.scale, closeTo(camera.scale * 2, 1e-6));
    });

    test('zoom does not escape the band even with repeated pinches', () {
      var camera = const MapCamera(centerX: 0.5, centerY: 0.5, scale: 512);
      for (var i = 0; i < 60; i++) {
        camera = camera.zoomAround(Offset(195, 150), size, 1.5);
      }
      expect(camera.zoom, lessThanOrEqualTo(MapCamera.maxZoom));
      for (var i = 0; i < 60; i++) {
        camera = camera.zoomAround(Offset(195, 150), size, 0.66);
      }
      expect(camera.zoom, greaterThanOrEqualTo(MapCamera.minZoom));
    });
  });
}
