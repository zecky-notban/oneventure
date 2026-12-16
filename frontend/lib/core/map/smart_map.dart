import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import '../widgets/app_card.dart';
import 'map_camera.dart';
import 'map_data.dart';
import 'map_painter.dart';
import 'map_style.dart';

/// A feature the user tapped, resolved to something readable.
@immutable
class MapSelection {
  final int featureIndex;
  final String layerName;
  final String kind;

  /// The feature's `name` tag, when it has one.
  final String? name;
  final Offset worldPoint;

  const MapSelection({
    required this.featureIndex,
    required this.layerName,
    required this.kind,
    this.name,
    required this.worldPoint,
  });
}

/// A real, offline map of Ilocos Sur 1st District.
///
/// Pan with one finger, pinch or double-tap to zoom, tap a feature to inspect
/// it. Rendering is done directly against the `.stmp` blob with a
/// [CustomPainter]; there is no tile server and no map plugin, so it works with
/// no network at all.
class SmartTourMap extends StatefulWidget {
  final MapData data;

  /// App-owned markers (backend tourist spots). Not part of the blob.
  final List<MapMarkerOverlay> markers;

  /// Called when an app marker is tapped. Checked before base features, since
  /// a marker is always drawn on top of whatever is beneath it.
  final ValueChanged<MapMarkerOverlay>? onMarkerTap;

  /// Called when a base feature is tapped. Null disables tap-to-inspect.
  final ValueChanged<MapSelection?>? onSelect;

  final bool showLabels;
  final bool interactive;

  /// Initial framing. Defaults to a zoom that fits the whole extract.
  final MapCamera? initialCamera;

  /// Bottom padding so the app can inset the map for a bottom sheet.
  final double bottomInset;

  const SmartTourMap({
    super.key,
    required this.data,
    this.markers = const [],
    this.onMarkerTap,
    this.onSelect,
    this.showLabels = true,
    this.interactive = true,
    this.initialCamera,
    this.bottomInset = 0,
  });

  @override
  State<SmartTourMap> createState() => SmartTourMapState();
}

class SmartTourMapState extends State<SmartTourMap>
    with TickerProviderStateMixin {
  late MapCamera _camera =
      const MapCamera(centerX: 0.5, centerY: 0.5, scale: 1);
  Size _size = Size.zero;

  MapSelection? _selection;
  bool _ready = false;

  /// True while a pan or pinch is in flight or coasting. Labels are suppressed
  /// during gestures: re-laying them out on every frame of a pinch is a large
  /// cost with no benefit, since the text is unreadable while the map moves.
  bool _gesturing = false;
  Timer? _gestureSettle;

  /// Fling/momentum: velocity from a finished pan gesture is applied as an
  /// exponential decay animation, so lifting a finger doesn't stop the map
  /// dead — it coasts as if it were a real sheet of paper.
  Ticker? _ticker;
  double _velocityX = 0;
  double _velocityY = 0;

  /// Log-zoom animation state. Zoom animates in log space so the perceived
  /// zoom speed is constant — linear zoom interleaves far-warmer pixels at the
  /// edges and cold pixels near the centre that read as a very unnatural jump.
  Ticker? _zoomTicker;
  double _zoomStart = 0;
  double _zoomTarget = 0;
  Offset _zoomScreenFocal = Offset.zero;
  Offset? _zoomFocalWorld;
  final int _zoomDurationMs = 260;

  late final AnimationController _flyController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  Animation<MapCamera>? _flyAnimation;

  MapData get data => widget.data;

  @override
  void initState() {
    super.initState();
    _flyController.addListener(_onFlyTick);
    _scheduleInitialFrame();
  }

  void _scheduleInitialFrame() {
    // The camera depends on the viewport, which is not known until first layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_ready) return;
      setState(() => _camera = _fitCamera());
    });
  }

  MapCamera _fitCamera() {
    final target = widget.initialCamera;
    if (target != null) return target.clampTo(_size);
    return MapCamera(
      centerX: 0.5,
      centerY: 0.5,
      scale: pow(2.0, MapCamera.zoomToFit(_size)).toDouble(),
    ).clampTo(_size);
  }

  @override
  void dispose() {
    _flyController.dispose();
    _gestureSettle?.cancel();
    _ticker?.dispose();
    _zoomTicker?.dispose();
    super.dispose();
  }

  /// Starts the decaying momentum animation. Each tick advances the camera by
  /// `velocity * e^(-decay * t) * dt`, which is the classic exponential-decay
  /// fling used by scrollables: fast at first, then a smooth roll-out rather
  /// than a dead stop.
  void _startFling() {
    const decay = 5.5; // 1/seconds; tuned so a flick coasts ~1.5 viewport-widths
    _stopFling();
    Duration last = Duration.zero;
    _ticker = createTicker((now) {
      if (last == Duration.zero) {
        last = now;
        return;
      }
      final dt = (now - last).inMicroseconds / Duration.microsecondsPerSecond;
      last = now;
      final decayFactor = exp(-decay * dt);
      _velocityX *= decayFactor;
      _velocityY *= decayFactor;
      setState(() {
        _camera = _camera
            .copyWith(
              centerX: _camera.centerX + _velocityX * dt / _camera.scale,
              centerY: _camera.centerY + _velocityY * dt / _camera.scale,
            )
            .clampTo(_size);
      });
      if (sqrt(_velocityX * _velocityX + _velocityY * _velocityY) < 30) {
        _stopFling();
        _gestureSettle?.cancel();
        _gestureSettle = Timer(const Duration(milliseconds: 60), () {
          if (mounted) setState(() => _gesturing = false);
        });
      }
    });
    _ticker!.start();
  }

  void _onFlyTick() {
    final anim = _flyAnimation;
    if (anim == null) return;
    setState(() {
      _camera = anim.value.clampTo(_size);
    });
  }

  /// Animated jump to a world position at a given zoom. Used when a list row
  /// or a waypoint chip asks the map to show somewhere.
  void flyTo(double worldX, double worldY, {double? zoom}) {
    if (_size.isEmpty) return;
    final targetZoom = zoom ?? max(_camera.zoom, 14.0);
    final to = MapCamera(
      centerX: worldX,
      centerY: worldY,
      scale: pow(2.0, targetZoom).toDouble(),
    ).clampTo(_size);
    _flyAnimation = Tween<MapCamera>(begin: _camera, end: to).animate(
      CurvedAnimation(parent: _flyController, curve: Curves.easeOutCubic),
    );
    _flyController
      ..reset()
      ..forward();
  }

  /// Exposed so screens can frame a spot without owning the camera.
  MapCamera get camera => _camera;

  MapSelection? get selection => _selection;

  void clearSelection() {
    if (_selection == null) return;
    setState(() => _selection = null);
    widget.onSelect?.call(null);
  }

  // ------------------------------------------------------------- gestures

  void _handleScaleStart(ScaleStartDetails details) {
    if (!widget.interactive) return;
    _flyController.stop();
    _stopFling();
    _stopZoomTicker();
    _gestureSettle?.cancel();
    if (!_gesturing) setState(() => _gesturing = true);
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    if (!_gesturing || !widget.interactive) return;

    // Momentum: reuse the pixel velocity of the last frames if the user was
    // panning fast enough not to be a "just stop here" gesture.
    final v = details.velocity.pixelsPerSecond;
    _velocityX = v.dx;
    _velocityY = v.dy;
    const minFlingSpeed = 120;
    if (v.distance > minFlingSpeed) {
      _startFling();
      return;
    }

    // No meaningful velocity: restore labels after a short settle so the map
    // does not relayout labels while it is still coasting.
    _gestureSettle?.cancel();
    _gestureSettle = Timer(const Duration(milliseconds: 90), () {
      if (mounted) setState(() => _gesturing = false);
    });
  }

  void _stopFling() {
    _ticker?.stop();
    _ticker = null;
  }

  void _stopZoomTicker() {
    _zoomTicker?.stop();
    _zoomTicker = null;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (!widget.interactive || _size.isEmpty) return;
    setState(() {
      if (details.scale != 1.0) {
        // Pinch. Flutter reports focalPointDelta relative to the previous
        // frame, so pan and pinch can be applied in either order.
        _camera = _camera
            .copyWith(
              centerX:
                  _camera.centerX - details.focalPointDelta.dx / _camera.scale,
              centerY:
                  _camera.centerY - details.focalPointDelta.dy / _camera.scale,
            )
            .zoomAround(details.localFocalPoint, _size, details.scale);
      } else {
        // Single-finger pan: the delta arrives in logical pixels, so convert
        // through world units.
        _camera = _camera.copyWith(
          centerX: _camera.centerX - details.focalPointDelta.dx / _camera.scale,
          centerY: _camera.centerY - details.focalPointDelta.dy / _camera.scale,
        ).clampTo(_size);
      }
    });
  }

  void _handleTapUp(TapUpDetails details) {
    if (!widget.interactive || _size.isEmpty) return;
    _stopFling();
    _stopZoomTicker();

    // Markers win over base features: they are drawn last, so a tap that
    // lands on one is unambiguously a marker tap.
    final marker = _hitTestMarker(details.localPosition);
    if (marker != null) {
      setState(() => _selection = null);
      widget.onMarkerTap?.call(marker);
      return;
    }

    if (widget.onSelect == null) return;
    final hit = _hitTest(details.localPosition);
    setState(() => _selection = hit);
    widget.onSelect?.call(hit);
  }

  /// Markers are hit-tested in screen space so the tap target stays a constant
  /// size regardless of zoom.
  MapMarkerOverlay? _hitTestMarker(Offset local) {
    final radius = MapStyle.markerTapRadius;
    MapMarkerOverlay? best;
    var bestDistance = double.infinity;
    for (final marker in widget.markers) {
      final screen = camera.toScreen(marker.x, marker.y, _size);
      final d = (screen - local).distance;
      if (d <= radius && d < bestDistance) {
        best = marker;
        bestDistance = d;
      }
    }
    return best;
  }

  void _handleDoubleTap(TapDownDetails details) {
    if (!widget.interactive || !_ready || _size.isEmpty) return;
    // Animate rather than snap — a 2x snap reads as a glitch.
    _animateZoomBy(1.7, details.localPosition);
  }

  // ------------------------------------------------------------ animations

  /// Animates a multiplicative zoom over ~260 ms, easing out so it starts
  /// fast and settles, and keeps [focal] — the screen point under which the
  /// world should remain stationary — pinned.
  void _animateZoomBy(double factor, Offset focal) {
    if (!widget.interactive || _size.isEmpty) return;
    _stopFling();
    _stopZoomTicker();
    final startZoom = log(_camera.scale) / ln2;
    final targetZoom = (startZoom + log(factor) / ln2)
        .clamp(MapCamera.minZoom, MapCamera.maxZoom);
    if ((targetZoom - startZoom).abs() < 0.001) return;

    _zoomStart = startZoom;
    _zoomTarget = targetZoom;
    _zoomScreenFocal = focal;
    _zoomFocalWorld = _camera.toWorld(focal, _size);
    _zoomTicker = createTicker(_onZoomTick);
    _zoomTicker!.start();
  }

  void _onZoomTick(Duration elapsed) {
    final t = (elapsed.inMilliseconds / _zoomDurationMs).clamp(0.0, 1.0);
    // easeOutCubic is the curve iOS and Google Maps use for gesture-settled
    // motion: fast start so it feels responsive, graceful settle.
    final eased = 1 - pow(1 - t, 3).toDouble();
    final zoom = _zoomStart + (_zoomTarget - _zoomStart) * eased;
    final nextScale = pow(2.0, zoom).toDouble();

    // The world point captured at animation start must stay under the focal
    // screen point for the whole animation.
    final focalWorld = _zoomFocalWorld;
    if (focalWorld == null) return;
    setState(() {
      _camera = MapCamera(
        centerX:
            focalWorld.dx - (_zoomScreenFocal.dx - _size.width / 2) / nextScale,
        centerY:
            focalWorld.dy - (_zoomScreenFocal.dy - _size.height / 2) / nextScale,
        scale: nextScale,
      ).clampTo(_size);
    });
    if (t >= 1.0) {
      _zoomTicker?.stop();
      _zoomTicker = null;
    }
  }

  // ----------------------------------------------------------- hit testing

  /// Finds the topmost feature under a local pixel position.
  ///
  /// Candidates come from the spatial index (a handful), then each is tested
  /// precisely — point-in-polygon for areas, distance-to-segment for lines.
  MapSelection? _hitTest(Offset local) {
    final world = _camera.toWorld(local, _size);
    final slack = MapStyle.tapSlop / _camera.scale;

    final candidates = <int, double>{};
    data.index.forEachInRect(
      world.dx - slack,
      world.dy - slack,
      world.dx + slack,
      world.dy + slack,
      (f) {
        if (_camera.zoom < data.minZoomOf(f)) return;
        // Unnamed building footprints are not registered places. Tapping one
        // used to pop a card reading "Building" with a blank name, which is
        // noise rather than information — so they are not selectable at all.
        if (data.layerNameOf(f) == 'building' && !data.featureIsRegistered(f)) {
          return;
        }
        final d = _distanceToFeature(f, world, slack: slack);
        if (d != null && d <= slack) {
          candidates[f] = d;
        }
      },
    );
    if (candidates.isEmpty) return null;

    // Prefer the tightest match, so tapping a house inside a block picks the
    // house rather than the block.
    final best =
        candidates.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
    final layer = data.layerNameOf(best);
    return MapSelection(
      featureIndex: best,
      layerName: layer,
      kind: _kindFor(layer, data.featureClass[best]),
      name: data.featureLabelText(best),
      worldPoint: world,
    );
  }

  String _kindFor(String layer, int cls) => switch (layer) {
        'highway' => MapStyle.describeRoadClass(cls),
        'waterway' => MapStyle.describeWaterwayClass(cls),
        'building' => MapStyle.describeBuilding(null),
        _ => MapStyle.describeLayer(layer),
      };

  /// Distance from a world point to a feature, or null if further than
  /// [slack]. Areas count as a hit when the point is inside them.
  double? _distanceToFeature(int feature, Offset point, {double slack = 1e9}) {
    final start = data.featureStart[feature];
    final count = data.featureCount[feature];
    if (count == 0) return null;

    if (data.featureIsArea(feature)) {
      if (_pointInPolygon(start, count, point)) return 0.0;
      return _distanceToRing(start, count, point);
    }

    var best = double.infinity;
    for (var i = 0; i < count - 1; i++) {
      final d = _distanceToSegment(
        Offset(data.nx[start + i], data.ny[start + i]),
        Offset(data.nx[start + i + 1], data.ny[start + i + 1]),
        point,
      );
      if (d < best) best = d;
      if (best > slack) break;
    }
    return best;
  }

  bool _pointInPolygon(int start, int count, Offset point) {
    var inside = false;
    final x = point.dx;
    final y = point.dy;
    var jx = data.nx[start + count - 1];
    var jy = data.ny[start + count - 1];
    for (var i = 0; i < count; i++) {
      final ix = data.nx[start + i];
      final iy = data.ny[start + i];
      if ((iy > y) != (jy > y) &&
          x < (jx - ix) * (y - iy) / (jy - iy) + ix) {
        inside = !inside;
      }
      jx = ix;
      jy = iy;
    }
    return inside;
  }

  double _distanceToRing(int start, int count, Offset point) {
    var best = double.infinity;
    for (var i = 0; i < count; i++) {
      final a = Offset(data.nx[start + i], data.ny[start + i]);
      final b = Offset(
        data.nx[start + (i + 1) % count],
        data.ny[start + (i + 1) % count],
      );
      final d = _distanceToSegment(a, b, point);
      if (d < best) best = d;
    }
    return best;
  }

  static double _distanceToSegment(Offset a, Offset b, Offset p) {
    final abx = b.dx - a.dx;
    final aby = b.dy - a.dy;
    final lenSq = abx * abx + aby * aby;
    if (lenSq == 0) {
      return (p - a).distance;
    }
    var t = ((p.dx - a.dx) * abx + (p.dy - a.dy) * aby) / lenSq;
    t = t.clamp(0.0, 1.0);
    final proj = Offset(a.dx + t * abx, a.dy + t * aby);
    return (p - proj).distance;
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (size != _size) {
          _size = size;
          if (!_ready) {
            _ready = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _size == size) {
                setState(() => _camera = _fitCamera());
              }
            });
          }
        }

        return ClipRect(
          child: Stack(
            children: [
              Positioned.fill(
                child: RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  gestures: {
                    ScaleGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                            ScaleGestureRecognizer>(
                      () => ScaleGestureRecognizer(),
                      (recognizer) {
                        recognizer
                          ..onStart = _handleScaleStart
                          ..onUpdate = _handleScaleUpdate
                          ..onEnd = _handleScaleEnd;
                      },
                    ),
                    TapGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                            TapGestureRecognizer>(
                      () => TapGestureRecognizer(),
                      (recognizer) {
                        recognizer.onTapUp = _handleTapUp;
                      },
                    ),
                    DoubleTapGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                            DoubleTapGestureRecognizer>(
                      () => DoubleTapGestureRecognizer(),
                      (recognizer) {
                        recognizer.onDoubleTapDown = _handleDoubleTap;
                      },
                    ),
                  },
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: size,
                      painter: MapPainter(
                        data: data,
                        camera: _camera,
                        markers: widget.markers,
                        showLabels: widget.showLabels && !_gesturing,
                        fast: _gesturing,
                        palette: MapPalette.of(Theme.of(context).brightness),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.interactive) _buildControls(context),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.25),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                // Keyed by the selection so re-tapping a different feature
                // cross-fades instead of rebuilding.
                child: _selection == null
                    ? const SizedBox.shrink(key: ValueKey('none'))
                    : KeyedSubtree(
                        key: ValueKey('sel-${_selection!.featureIndex}'),
                        child: _buildSelectionCard(context),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControls(BuildContext context) {
    return Positioned(
      right: AppSpacing.md,
      bottom: AppSpacing.md + widget.bottomInset,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MapControl(
            icon: Icons.add_rounded,
            tooltip: 'Zoom in',
            onTap: () => _animateZoomBy(1.8, Offset(_size.width / 2, _size.height / 2)),
          ),
          const SizedBox(height: AppSpacing.sm),
          _MapControl(
            icon: Icons.remove_rounded,
            tooltip: 'Zoom out',
            onTap: () => _animateZoomBy(
              1 / 1.8,
              Offset(_size.width / 2, _size.height / 2),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _MapControl(
            icon: Icons.fit_screen_rounded,
            tooltip: 'Fit whole district',
            onTap: () => setState(() => _camera = _fitCamera()),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionCard(BuildContext context) {
    final sel = _selection!;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.md,
          right: AppSpacing.md,
          bottom: AppSpacing.md + widget.bottomInset,
        ),
        child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        boxShadow: context.appColors.shadowHigh,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: context.appColors.primary.withValues(alpha: 0.14),
                borderRadius: AppRadius.allSm,
              ),
              child: Icon(
                _iconFor(sel.layerName),
                size: 18,
                color: context.appColors.primary,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    sel.name ?? sel.kind,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyStrong,
                  ),
                  Text(
                    sel.kind,
                    style: context.text.captionMuted,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              tooltip: 'Dismiss',
              onPressed: clearSelection,
            ),
          ],
        ),
        ),
      ),
    );
  }

  static IconData _iconFor(String layer) => switch (layer) {
        'building' => Icons.home_rounded,
        'highway' => Icons.route_rounded,
        'water' => Icons.water_rounded,
        'waterway' => Icons.water_drop_rounded,
        'green' => Icons.park_rounded,
        _ => Icons.place_rounded,
      };
}

class _MapControl extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _MapControl({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: context.appColors.surface,
        borderRadius: AppRadius.allSm,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,            child: Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: AppRadius.allSm,
              border: Border.all(color: context.appColors.cardBorder),
            ),
            child: Icon(icon, size: 20, color: context.appColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

/// Loads, decodes, and caches the map blob.
///
/// Decoding 425k points takes long enough to be visible, so the asset is read
/// on the main isolate and the pure decode runs on a background isolate via
/// [compute]. The result is cached process-wide.
class MapDataLoader {
  MapDataLoader._();

  static Future<MapData>? _pending;
  static MapData? _cached;

  static MapData? get cached => _cached;

  static Future<MapData> load({String assetPath = kMapAssetPath}) {
    final cached = _cached;
    if (cached != null) return Future.value(cached);
    return _pending ??= _load(assetPath);
  }

  /// Test seam: install a prebuilt [MapData] without touching the asset bundle.
  @visibleForTesting
  static void install(MapData data) => _cached = data;

  /// Drops the cached map so the next [load] decodes the asset again. Used by
  /// the retry button when the asset failed to load.
  static void clearCache() {
    _cached = null;
    _pending = null;
  }

  @visibleForTesting
  static void reset() => clearCache();

  static Future<MapData> _load(String assetPath) async {
    try {
      final byteData = await rootBundle.load(assetPath);
      final bytes = byteData.buffer
          .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
      final data = await compute(decodeMapBytes, bytes);
      _cached = data;
      return data;
    } finally {
      _pending = null;
    }
  }
}

/// Top-level so [compute] can run it on a background isolate.
MapData decodeMapBytes(Uint8List bytes) => MapData.parse(bytes);
