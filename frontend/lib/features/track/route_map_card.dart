import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/map/curated_map_panel.dart';
import '../../core/map/district_bounds.dart';
import '../../core/map/oneventure_map.dart';
import '../../core/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../data/app_store.dart';
import '../../data/gps_service.dart';
import '../../data/models.dart';
import '../../data/route_service.dart';
import '../../data/oneventure_api.dart';
import '../../core/utils/route_following.dart';

/// The route map used by Track: real OpenFreeMap tiles of the district
/// with the trip's stops, the live GPS position, and the route line to the next
/// stop.
///
/// The line follows the road (see [RouteService]) whenever the routing engine
/// answers. Without a live GPS fix the whole planned route is drawn between the
/// trip's stops, so the map still shows the journey before tracking starts.
///
/// Some environments have no usable location (desktop, web preview, a denied
/// permission). [fallbackToStraight] keeps a solid line on the map in that case
/// so the route never silently disappears; Track leaves it off for the live leg
/// unless it explicitly wants an approximate line.
class RouteMapCard extends StatefulWidget {
  final OneVentureApi api;

  /// Live GPS position when tracking is active, otherwise null.
  final GpsFix? gpsFix;

  /// Ordered trip stops.
  final List<Destination> stops;

  /// The destination the Traveler is navigating to, when one is selected.
  final Destination? destination;

  /// Where the trip starts when there is no live fix yet. This lets the card
  /// draw the first leg from the planner's start point instead of showing an
  /// empty map on a device with no location service.
  final ({double latitude, double longitude})? origin;

  /// Draw a solid line between the waypoints when the routing engine cannot
  /// answer. Off by default because a straight chord is not a road; Track turns
  /// it on so a demo/offline session still shows where it is heading.
  final bool fallbackToStraight;

  /// Gas stations near the route, drawn as small amber markers — noticeable,
  /// but never a popup. Empty by default (no stations nearby, no clutter).
  final List<RouteFuelStop> fuelStops;

  final bool showLegend;

  /// Re-asks the OS for the device position. When provided, the map shows a
  /// locate button so a missed first fix is never a dead end; the owner keeps
  /// the GPS state.
  final VoidCallback? onRefreshLocation;
  final bool locating;
  final String? locationError;

  RouteMapCard({
    super.key,
    OneVentureApi? api,
    this.gpsFix,
    this.stops = const [],
    this.destination,
    this.origin,
    this.fallbackToStraight = false,
    this.fuelStops = const [],
    this.showLegend = true,
    this.onRefreshLocation,
    this.locating = false,
    this.locationError,
  }) : api = api ?? OneVentureApi.instance;

  /// Frames the points the trip actually visits inside the district.
  @visibleForTesting
  static ({double latitude, double longitude, double zoom}) cameraFor(
    List<Destination> stops, {
    GpsFix? gpsFix,
    Destination? destination,
    ({double latitude, double longitude})? origin,
  }) {
    final points = <({double latitude, double longitude})>[
      for (final stop in stops)
        if (_inDistrict(stop))
          (latitude: stop.latitude, longitude: stop.longitude),
      if (destination != null && _inDistrict(destination))
        (latitude: destination.latitude, longitude: destination.longitude),
      if (gpsFix != null && _inDistrictPoint(gpsFix.latitude, gpsFix.longitude))
        (latitude: gpsFix.latitude, longitude: gpsFix.longitude),
      if (origin != null && _inDistrictPoint(origin.latitude, origin.longitude))
        (latitude: origin.latitude, longitude: origin.longitude),
    ];

    if (points.isEmpty) {
      return (
        latitude: DistrictBounds.center.latitude,
        longitude: DistrictBounds.center.longitude,
        zoom: DistrictBounds.minZoom + 1,
      );
    }

    var minLat = points.first.latitude;
    var maxLat = minLat;
    var minLon = points.first.longitude;
    var maxLon = minLon;
    for (final point in points) {
      minLat = point.latitude < minLat ? point.latitude : minLat;
      maxLat = point.latitude > maxLat ? point.latitude : maxLat;
      minLon = point.longitude < minLon ? point.longitude : minLon;
      maxLon = point.longitude > maxLon ? point.longitude : maxLon;
    }

    final latSpan = (maxLat - minLat) * _kmPerDegreeLat;
    final lonSpan = (maxLon - minLon) * _kmPerDegreeLonAtVigan;
    final biggest = latSpan > lonSpan ? latSpan : lonSpan;
    final zoom = biggest <= 0.2
        ? 15.5
        : (15.5 - _log2(biggest / 0.7)).clamp(
            DistrictBounds.minZoom,
            DistrictBounds.maxZoom,
          );

    return (
      latitude: (minLat + maxLat) / 2,
      longitude: (minLon + maxLon) / 2,
      zoom: zoom,
    );
  }

  static const double _kmPerDegreeLat = 110.57;
  static const double _kmPerDegreeLonAtVigan = 111.32 * 0.9535;

  static double _log2(double v) {
    var value = v;
    var result = 0.0;
    if (value <= 0) return 0;
    while (value > 1) {
      value /= 2;
      result += 1;
    }
    while (value < 1 && value > 0) {
      value *= 2;
      result -= 1;
    }
    return result;
  }

  /// Marker label for a station: its name plus the price for the traveler's
  /// current fuel type, when one is published.
  static String _fuelLabel(Destination station) {
    final price = AppStore.instance.stationPriceFor(station);
    return price == null
        ? station.name
        : '${station.name} · ₱${price.toStringAsFixed(2)}/L';
  }

  static bool _inDistrict(Destination destination) =>
      _inDistrictPoint(destination.latitude, destination.longitude);

  static bool _inDistrictPoint(double latitude, double longitude) =>
      DistrictBounds.contains(latitude, longitude);

  @override
  State<RouteMapCard> createState() => _RouteMapCardState();
}

class _RouteMapCardState extends State<RouteMapCard> {
  /// Phone cards keep the compact strip; tablets and desktops grow the map so
  /// the route reads at a glance instead of as a letterbox.
  static double _heightFor(WindowSize size) => switch (size) {
        WindowSize.compact => 288,
        WindowSize.medium => 360,
        WindowSize.expanded => 480,
      };

  /// Degrees of movement (~275 m) before a moving origin triggers a new
  /// request. Tracking delivers a fix every ~8 m; re-routing on each one would
  /// hammer a shared routing server for a line that looks the same.
  static const double _originRefreshDegrees = 0.0025;

  RoutePath? _path;

  /// The waypoints the current request was built from.
  List<({double latitude, double longitude})> _routed = const [];
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_resolveRoute());
  }

  @override
  void didUpdateWidget(RouteMapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_needsNewRoute()) unawaited(_resolveRoute());
  }

  /// The stop this leg leads to: the navigation target, or the itinerary's
  /// first stop. With no live position the whole planned route is drawn, so
  /// every stop after this one still appears on the map.
  ({double latitude, double longitude})? _targetStop() {
    final destination = widget.destination;
    if (destination != null) {
      return (latitude: destination.latitude, longitude: destination.longitude);
    }
    if (widget.stops.isEmpty) return null;
    final first = widget.stops.first;
    return (latitude: first.latitude, longitude: first.longitude);
  }

  /// The line to draw.
  ///
  /// With a live fix this is the current leg: position to the next stop. Without
  /// one it is the planned route through every stop, framed from the planner's
  /// start when there is only a single stop.
  List<({double latitude, double longitude})> _waypoints() {
    final target = _targetStop();
    final gps = widget.gpsFix;
    // A fix outside the district cannot be framed on the locked map, so treat
    // it like no fix and fall back to the planned route.
    final hasGps =
        gps != null &&
        !gps.latitude.isNaN &&
        !gps.longitude.isNaN &&
        RouteMapCard._inDistrictPoint(gps.latitude, gps.longitude);
    if (hasGps && target != null) {
      if ((gps.latitude - target.latitude).abs() < 1e-6 &&
          (gps.longitude - target.longitude).abs() < 1e-6) {
        return const [];
      }
      return [(latitude: gps.latitude, longitude: gps.longitude), target];
    }

    // No live fix: route the plan itself so the map is never left blank.
    final planned = <({double latitude, double longitude})>[];
    void add(double latitude, double longitude) {
      if (latitude.isNaN || longitude.isNaN) return;
      if (planned.isNotEmpty) {
        final last = planned.last;
        if ((last.latitude - latitude).abs() < 1e-6 &&
            (last.longitude - longitude).abs() < 1e-6) {
          return;
        }
      }
      planned.add((latitude: latitude, longitude: longitude));
    }

    for (final stop in widget.stops) {
      if (RouteMapCard._inDistrict(stop)) add(stop.latitude, stop.longitude);
    }
    final destination = widget.destination;
    if (destination != null &&
        !widget.stops.any((stop) => stop.id == destination.id) &&
        RouteMapCard._inDistrict(destination)) {
      add(destination.latitude, destination.longitude);
    }
    if (planned.length >= 2) return planned;

    final origin = widget.origin;
    if (origin != null && target != null) {
      if ((origin.latitude - target.latitude).abs() < 1e-6 &&
          (origin.longitude - target.longitude).abs() < 1e-6) {
        return const [];
      }
      return [origin, target];
    }
    return const [];
  }

  bool _hasLiveFix() {
    final gps = widget.gpsFix;
    return gps != null && !gps.latitude.isNaN && !gps.longitude.isNaN;
  }

  bool _needsNewRoute() {
    final points = _waypoints();
    if (points.length != _routed.length) return true;
    if (points.isEmpty) return false;
    if (points.length == 1) return points.first != _routed.first;

    // With a live fix every planned waypoint except the moving origin must
    // match exactly. The planned route has no moving origin, so all of it must
    // match.
    final firstFixed = _hasLiveFix() ? 1 : 0;
    for (var i = firstFixed; i < points.length; i++) {
      if (points[i] != _routed[i]) return true;
    }
    if (firstFixed == 0) return false;
    final origin = points.first;
    final routedOrigin = _routed.first;
    return (origin.latitude - routedOrigin.latitude).abs() >
            _originRefreshDegrees ||
        (origin.longitude - routedOrigin.longitude).abs() >
            _originRefreshDegrees;
  }

  Future<void> _resolveRoute() async {
    final points = _waypoints();
    final fixedChanged = !_sameFixedWaypoints(_routed, points);
    _routed = points;
    final requestId = ++_requestId;

    if (points.length < 2) {
      if (_path != null) setState(() => _path = null);
      return;
    }
    // A line for the previous stops would be misleading while the new one
    // loads; a line for the same stops and a slightly moved origin is not.
    if (fixedChanged && _path != null) setState(() => _path = null);

    final path = await RouteService.instance.route(points);
    if (!mounted || requestId != _requestId) return;
    setState(() => _path = path);
  }

  bool _sameFixedWaypoints(
    List<({double latitude, double longitude})> a,
    List<({double latitude, double longitude})> b,
  ) {
    if (a.length != b.length) return false;
    if (a.isEmpty) return true;
    final firstFixed = _hasLiveFix() ? 1 : 0;
    for (var i = firstFixed; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The road path, or an approximate chord when the card allows it and the
  /// engine cannot answer. A straight chord is not a road, so it is only a
  /// fallback for demos/offline sessions that would otherwise show no route.
  List<MapLineOverlay> _lines() {
    final path = _path;
    if (path != null && path.points.length >= 2) {
      return [
        MapLineOverlay(
          id: 'road-route',
          points: path.points,
          color: context.appColors.coral,
          width: 4,
        ),
      ];
    }
    if (!widget.fallbackToStraight) return const [];
    final points = _waypoints();
    if (points.length < 2) return const [];
    return [
      MapLineOverlay(
        id: 'route-fallback',
        points: points,
        color: context.appColors.coral.withValues(alpha: 0.55),
        width: 3,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    // Not a ClipRRect. `MapLibreMap` is a platform view, and Flutter cannot
    // reliably clip a platform view with a rounded rect: the clip targets a
    // view Flutter does not own, and on Android the composited result can stop
    // forwarding touches to the map.
    return Container(
      decoration: BoxDecoration(
        borderRadius: AppRadius.allLg,
        border: Border.all(color: context.appColors.cardBorder),
      ),
      child: SizedBox(
        height: _heightFor(context.windowSize),
        child: CuratedMapPanel(
          api: widget.api,
          markers: [
            ..._markersFor(
              widget.stops,
              widget.gpsFix,
              widget.destination,
              widget.origin,
              context.appColors,
            ),
            // Station markers sit under the trip markers in z-order, so the
            // route stays the loudest thing on the map.
            for (final stop in widget.fuelStops) ...[
              if (RouteMapCard._inDistrict(stop.station))
                MapMarkerOverlay(
                  id: 'fuel-${stop.station.id}',
                  latitude: stop.station.latitude,
                  longitude: stop.station.longitude,
                  label: RouteMapCard._fuelLabel(stop.station),
                  color: context.appColors.amber,
                ),
            ],
          ],
          lines: _lines(),
          initialCamera: RouteMapCard.cameraFor(
            widget.stops,
            gpsFix: widget.gpsFix,
            destination: widget.destination,
            origin: widget.origin,
          ),
          overlayBuilder: (context, places) => Stack(
            children: [
              const Positioned(
                bottom: AppSpacing.sm,
                left: AppSpacing.sm,
                child: MapAttribution(),
              ),
              if (widget.stops.isNotEmpty)
                Positioned(
                  top: AppSpacing.md,
                  right: AppSpacing.md,
                  child: _StopCountChip(count: widget.stops.length),
                ),
              // Locate control: re-asks the OS for the position, so a missed
              // first fix (or a permission granted later) is never a dead end.
              if (widget.onRefreshLocation != null)
                Positioned(
                  top: AppSpacing.md,
                  left: AppSpacing.md,
                  child: Row(
                    children: [
                      _LocateButton(
                        busy: widget.locating,
                        onTap: widget.onRefreshLocation!,
                      ),
                      if (widget.locationError != null) ...[
                        const SizedBox(width: AppSpacing.sm),
                        _LocationPill(
                          message: widget.locationError!,
                          onRetry: widget.onRefreshLocation!,
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static List<MapMarkerOverlay> _markersFor(
    List<Destination> stops,
    GpsFix? gps,
    Destination? destination,
    ({double latitude, double longitude})? origin,
    AppColors palette,
  ) {
    final markers = <MapMarkerOverlay>[];
    final hasGps =
        gps != null &&
        !gps.latitude.isNaN &&
        !gps.longitude.isNaN &&
        RouteMapCard._inDistrictPoint(gps.latitude, gps.longitude);
    for (var i = 0; i < stops.length; i++) {
      final stop = stops[i];
      if (!RouteMapCard._inDistrict(stop)) continue;
      markers.add(
        MapMarkerOverlay(
          id: 'stop-${stop.id}',
          latitude: stop.latitude,
          longitude: stop.longitude,
          label: '${i + 1}. ${stop.name}',
          color: destination?.id == stop.id
              ? palette.coral
              : palette.primary,
          selected: destination?.id == stop.id,
        ),
      );
    }

    if (destination != null && !stops.any((s) => s.id == destination.id)) {
      if (RouteMapCard._inDistrict(destination)) {
        markers.add(
          MapMarkerOverlay(
            id: 'destination-${destination.id}',
            latitude: destination.latitude,
            longitude: destination.longitude,
            label: destination.name,
            color: palette.coral,
            selected: true,
          ),
        );
      }
    }

    if (!hasGps &&
        origin != null &&
        RouteMapCard._inDistrictPoint(origin.latitude, origin.longitude)) {
      markers.add(
        MapMarkerOverlay(
          id: 'route-origin',
          latitude: origin.latitude,
          longitude: origin.longitude,
          label: 'Start',
          color: palette.green,
        ),
      );
    }

    if (hasGps) {
      markers.add(
        MapMarkerOverlay(
          id: 'gps',
          latitude: gps.latitude,
          longitude: gps.longitude,
          label: 'You are here',
          color: palette.green,
          selected: true,
        ),
      );
    }
    return markers;
  }
}

class _LocateButton extends StatelessWidget {
  final bool busy;
  final VoidCallback onTap;

  const _LocateButton({required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appColors.background.withValues(alpha: 0.94),
        borderRadius: AppRadius.allPill,
        border: Border.all(color: context.appColors.cardBorder),
      ),
      child: SizedBox(
        width: 38,
        height: 34,
        child: Center(
          child: busy
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : IconButton(
                  tooltip: 'Show my location',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.my_location_rounded,
                    size: 18,
                    color: context.appColors.primary,
                  ),
                  onPressed: onTap,
                ),
        ),
      ),
    );
  }
}

class _LocationPill extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _LocationPill({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appColors.background.withValues(alpha: 0.94),
        borderRadius: AppRadius.allPill,
        border: Border.all(color: context.appColors.cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 5,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.location_disabled_rounded,
              size: 14,
              color: context.appColors.coral,
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(message, style: context.text.caption),
            const SizedBox(width: AppSpacing.sm),
            GestureDetector(
              onTap: onRetry,
              child: Text(
                'Retry',
                style: context.text.caption.copyWith(
                  color: context.appColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StopCountChip extends StatelessWidget {
  final int count;
  const _StopCountChip({required this.count});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appColors.surface.withValues(alpha: 0.9),
        borderRadius: AppRadius.allPill,
        border: Border.all(color: context.appColors.cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm + 2,
          vertical: AppSpacing.xs + 1,
        ),
        child: Text(
          '$count ${count == 1 ? 'stop' : 'stops'}',
          style: context.text.caption.copyWith(
            color: context.appColors.textPrimary,
            fontSize: 10,
          ),
        ),
      ),
    );
  }
}
