import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_nav.dart';
import '../../core/responsive.dart';
import '../../core/map/district_bounds.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/trip_estimator.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/trip_metric.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../data/fuel_models.dart';
import '../../data/gps_service.dart';
import '../../data/models.dart';
import '../../data/pending_arrival.dart';
import '../../data/planner_service.dart';
import '../../data/route_service.dart';
import '../../data/trip_session.dart';
import '../../core/utils/route_following.dart';
import 'route_map_card.dart';

/// Live tracking, plus automatic segment recording.
///
/// Starting a trip opens one segment per destination. [ArrivalDetector] decides
/// when a stop is genuinely reached, the segment is closed, and the Traveler is
/// asked whether the fuel estimate is right. Confirming or correcting saves that
/// answer; the next segment opens when the Traveler leaves the stop.
class TrackScreen extends StatefulWidget {
  final String? initialDestinationId;

  final bool showBack;

  /// Saved trip this session belongs to, when opened from a trip.
  final String? tripId;

  /// Full itinerary in order. When null the session follows the picker.
  final List<Destination>? itinerary;

  const TrackScreen({
    super.key,
    this.initialDestinationId,
    this.showBack = false,
    this.tripId,
    this.itinerary,
  });

  @override
  State<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends State<TrackScreen> {
  String? _destinationId;
  String? _trackedPlanId;
  final GpsService _gps = GpsService();
  StreamSubscription<GpsFix>? _gpsSub;

  GpsFix? _gpsFix;

  /// A synthetic position stream for demos. It walks the marker along the
  /// plan's road geometry (see [RouteService]) so tracking can be shown
  /// without a device moving or a location service.
  Timer? _simTimer;
  bool _simulating = false;
  double? _simLatitude;
  double? _simLongitude;

  /// The road path the simulation is currently walking, and how far along it
  /// the demo position is. Null — while the engine is asked, or when it cannot
  /// answer — falls back to walking the straight chord to the stop.
  SimPath? _simPath;

  /// The stop the current [_simPath] leads to, so a leg change re-requests.
  String? _simPathFor;

  /// Metres already walked along [_simPath].
  double _simPathMeters = 0;

  /// True while the road geometry for the current leg is being fetched: the
  /// demo holds position for that instant rather than jumping off-route.
  bool _simRouting = false;

  /// Where the device was at the moment the destination was picked.
  GpsFix? _originFix;
  bool _capturePending = false;

  bool _gpsDenied = false;
  bool _gpsStarting = false;

  // --- Segment recording -----------------------------------------------------

  final ArrivalDetector _detector = ArrivalDetector();
  final SegmentRecorder _recorder = SegmentRecorder();
  final PendingArrivalStore _pendingStore = PendingArrivalStore();

  bool _recording = false;
  bool _paused = false;
  bool _busy = false;

  /// A simulated session has no server row to write to. Arrivals stay local so
  /// the demo never depends on the backend being up.
  bool _demoSession = false;

  /// True between arriving and setting off for the next stop.
  bool _awaitingContinue = false;
  bool _awaitingDeparture = false;
  GpsFix? _departureFix;

  /// Arrival whose segment save is still owed. Survives a restart; a normal
  /// arrival saves and advances immediately, then offers the rating as an
  /// optional action.
  PendingFuelConfirmation? _pending;

  int? _segmentId;
  int _sequence = 0;
  int _stopIndex = 0;
  int _savedSegments = 0;

  // What the open segment was started with, kept so a lost start response can
  // be replayed under the same client id.
  String? _openClientId;
  int? _openVehicleId;
  double? _openStartLat;
  double? _openStartLon;
  double? _openPlannedKm;
  int? _openDestinationId;

  /// Points not yet accepted by the server; retried on the next flush.
  final List<Map<String, dynamic>> _queue = [];

  static const int _flushEvery = 8;

  Timer? _dwellTimer;

  @override
  void initState() {
    super.initState();
    _destinationId = widget.initialDestinationId;
    if (_destinationId != null) _captureOrigin();
    // Track follows the trip selected in the Planner; there is no selector
    // here. A selection made while this tab is open resets the route.
    _trackedPlanId = PlannerStore.instance.selectedPlan?.id;
    PlannerStore.instance.addListener(_onPlanChanged);
    AppNav.instance.addListener(_onNavChanged);
    unawaited(_restorePending());
    _dwellTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _tickArrival(),
    );
    _startGps();
  }

  @override
  void dispose() {
    PlannerStore.instance.removeListener(_onPlanChanged);
    AppNav.instance.removeListener(_onNavChanged);
    _dwellTimer?.cancel();
    _simTimer?.cancel();
    // A session left running is closed as interrupted so the partial track is
    // kept. An arrival awaiting confirmation stays open for that confirmation.
    if (_segmentId != null && _pending == null) {
      unawaited(_closeSegment(status: 'interrupted'));
    }
    _gpsSub?.cancel();
    _gps.dispose();
    super.dispose();
  }

  void _onNavChanged() {
    final requested = AppNav.instance.trackDestinationId;
    if (requested == null) return;
    if (!mounted) return;
    setState(() {
      _destinationId = requested;
      _captureOrigin();
    });
    AppNav.instance.clearTrackDestination();
  }

  /// Follows the trip selected in the Planner.
  ///
  /// A running session keeps its own route; a new selection only resets the
  /// stop position when nothing is being recorded.
  void _onPlanChanged() {
    final id = PlannerStore.instance.selectedPlan?.id;
    if (id == _trackedPlanId) return;
    _trackedPlanId = id;
    if (!mounted || _recording || _simulating) return;
    setState(() {
      _stopIndex = 0;
      _sequence = 0;
      _savedSegments = 0;
      _awaitingContinue = false;
      _awaitingDeparture = false;
      _departureFix = null;
    });
  }

  Future<void> _startGps() async {
    if (_simulating) return;
    setState(() {
      _gpsStarting = true;
      _gpsDenied = false;
    });
    try {
      await _gps.start();
      if (!mounted) return;
      setState(() {
        _gpsDenied = _gps.permissionDenied || _gps.serviceOff;
        _gpsStarting = false;
      });
      if (_gpsDenied) return;
      _gpsSub ??= _gps.stream.listen(_applyFix);
      // The stream only fires after ~8 m of movement, so standing still the
      // stream never delivers. The one-shot is what actually produces a fix
      // for "Try again" — and it falls back to the OS's last known position.
      final fix = await _gps.currentPosition();
      if (!mounted) return;
      _applyFix(_usableFix(fix) ?? _gps.last);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _gpsDenied = true;
        _gpsStarting = false;
      });
    }
  }

  void _applyFix(GpsFix? fix) {
    if (!mounted) return;
    final usable = _usableFix(fix);
    setState(() {
      _gpsFix = usable;
      if (usable != null && _capturePending) {
        _originFix = usable;
        _capturePending = false;
      }
    });
    if (usable == null) return; // NaN fix: no position to work with.
    _maybeDepart(usable);
    _feedSession(usable);
  }

  void _captureOrigin() {
    final fix = _usableFix(_gpsFix) ?? _usableFix(_gps.last);
    _originFix = fix;
    _capturePending = fix == null;
  }

  static GpsFix? _usableFix(GpsFix? fix) =>
      fix == null || fix.latitude.isNaN || fix.longitude.isNaN ? null : fix;

  static bool _inDistrict(GpsFix fix) =>
      DistrictBounds.contains(fix.latitude, fix.longitude);

  // --- Simulation ------------------------------------------------------------

  /// Starts a demo position that walks along the planned route.
  ///
  /// This is intentionally explicit rather than a hidden debug switch: it makes
  /// the Track tab useful on a desktop/web preview and lets tracking be shown
  /// without anyone driving. Real GPS is stopped while it runs, so the two
  /// sources never fight over the marker.
  Future<void> _startSimulation() async {
    final stops = _sessionStops;
    if (stops.isEmpty) {
      showAppSnack(context, 'Pick a trip in the Planner first.');
      return;
    }
    if (_simulating) return;

    final live = _usableFix(_gpsFix) ?? _usableFix(_gps.last);
    final origin = live != null && _inDistrict(live)
        ? live
        : _simulationOrigin(stops.first);
    final start = _nudgeOffStop(origin, stops.first);

    _simTimer?.cancel();
    _gpsSub?.cancel();
    _gpsSub = null;
    // Stop the real stream without waiting on the platform: in a demo the GPS
    // must never delay the first simulated fix, and a plugin that ignores the
    // cancel call would otherwise freeze the button.
    unawaited(_gps.stop());
    if (!mounted) return;

    setState(() {
      _simulating = true;
      _gpsDenied = false;
      _gpsStarting = false;
      _simLatitude = start.latitude;
      _simLongitude = start.longitude;
      // Each leg asks the routing engine for the road path and walks it; until
      // the answer arrives the demo holds position instead of cutting corners.
      _simPath = null;
      _simPathFor = null;
      _simPathMeters = 0;
      _simRouting = false;
      if (!_recording && !_awaitingContinue && _pending == null) {
        // A finished session leaves the index at the end; a new demo starts at
        // the first stop again.
        _stopIndex = 0;
        _sequence = 0;
        _savedSegments = 0;
      }
    });
    _applyFix(start);

    // Starting the demo should also start recording, otherwise the marker moves
    // but no segment is ever opened. A failed start leaves the simulation
    // running so the map can still be demonstrated.
    if (!_recording && _pending == null && !_awaitingContinue) {
      await _startSession();
    }
    if (!mounted || !_simulating) return;
    _simTimer?.cancel();
    _simTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _tickSimulation(),
    );
  }

  void _tickSimulation() {
    if (!mounted || !_simulating || _paused) return;
    if (_busy || _pending != null) return;
    final stop = _currentStop;
    final latitude = _simLatitude;
    final longitude = _simLongitude;
    if (stop == null) {
      _stopSimulation();
      return;
    }
    if (latitude == null || longitude == null) return;

    // The road geometry for this leg is on its way: hold the marker instead of
    // cutting a chord that the route line will contradict.
    if (_simRouting) return;

    // 30 m every half second is ~216 km/h of wall-clock movement: fast enough
    // to watch a leg complete, slow enough that the map does not jump.
    const stepMeters = 30.0;

    // Follow the leg's road path when the engine answered; the straight chords
    // below remain the offline fallback.
    final path = _simPathFor == stop.name ? _simPath : null;
    if (path != null) {
      final nextMeters = _simPathMeters + stepMeters;
      final arrived = nextMeters >= path.totalMeters;
      final next = arrived
          ? GpsFix(
              latitude: stop.latitude,
              longitude: stop.longitude,
              speedMps: 0,
              accuracyM: 6,
            )
          : GpsFix(
              latitude: path.positionAt(nextMeters).latitude,
              longitude: path.positionAt(nextMeters).longitude,
              speedMps: 16.7,
              accuracyM: 6,
            );
      setState(() {
        _simPathMeters = arrived ? path.totalMeters : nextMeters;
        _simLatitude = next.latitude;
        _simLongitude = next.longitude;
      });
      _applyFix(next);
      return;
    }

    // Ask the engine for this leg once; until it answers (or gives up) the
    // straight-chord walk keeps the demo moving.
    _requestSimLeg(stop);

    final current = GpsFix(
      latitude: latitude,
      longitude: longitude,
      speedMps: 0,
      accuracyM: 6,
    );
    final target = GpsFix(
      latitude: stop.latitude,
      longitude: stop.longitude,
      speedMps: 0,
      accuracyM: 6,
    );
    final remaining = distanceMeters(current, target);
    final atStop = remaining <= stepMeters;
    final ratio = atStop ? 1.0 : stepMeters / remaining;
    final next = GpsFix(
      latitude: latitude + (stop.latitude - latitude) * ratio,
      longitude: longitude + (stop.longitude - longitude) * ratio,
      speedMps: atStop ? 0 : 16.7,
      accuracyM: 6,
    );

    setState(() {
      _simLatitude = next.latitude;
      _simLongitude = next.longitude;
    });
    _applyFix(next);
  }

  /// Fetches the road geometry from the demo position to [stop]. The map card
  /// requests the same two waypoints, so the answer is usually already cached.
  Future<void> _requestSimLeg(SessionStop stop) async {
    final latitude = _simLatitude;
    final longitude = _simLongitude;
    if (latitude == null || longitude == null) return;
    _simRouting = true;
    final from = (latitude: latitude, longitude: longitude);
    final to = (latitude: stop.latitude, longitude: stop.longitude);
    RoutePath? path;
    try {
      path = await RouteService.instance.route([from, to]);
    } catch (_) {
      // Routing failures are normal (offline, rate limit); the walk continues
      // on straight chords.
    }
    if (!mounted || !_simulating) return;
    if (_currentStop?.name != stop.name) {
      // The leg changed while fetching: the next tick will ask again.
      setState(() => _simRouting = false);
      return;
    }
    final simPath = SimPath.fromPoints(path?.points ?? const []);
    setState(() {
      _simPath = simPath;
      _simPathFor = simPath == null ? null : stop.name;
      _simPathMeters = 0;
      _simRouting = false;
    });
  }

  /// The planner's start, or a point a couple of kilometres from [stop] when
  /// the start is basically on top of it. A demo needs visible travel.
  GpsFix _simulationOrigin(SessionStop stop) {
    final prefs = PlannerStore.instance.preferences;
    final planned = GpsFix(
      latitude: prefs.startLat,
      longitude: prefs.startLon,
      speedMps: 0,
      accuracyM: 8,
    );
    final target = GpsFix(
      latitude: stop.latitude,
      longitude: stop.longitude,
      speedMps: 0,
      accuracyM: 8,
    );
    if (distanceMeters(planned, target) >= 800) return planned;
    return GpsFix(
      latitude: stop.latitude - 0.012,
      longitude: stop.longitude - 0.016,
      speedMps: 0,
      accuracyM: 8,
    );
  }

  /// Keeps a demo start from sitting exactly on the first stop, where the
  /// arrival detector would fire before any movement is visible.
  GpsFix _nudgeOffStop(GpsFix origin, SessionStop stop) {
    final target = GpsFix(
      latitude: stop.latitude,
      longitude: stop.longitude,
      speedMps: 0,
      accuracyM: 8,
    );
    if (distanceMeters(origin, target) >= 120) return origin;
    return GpsFix(
      latitude: origin.latitude - 0.012,
      longitude: origin.longitude - 0.016,
      speedMps: 0,
      accuracyM: 8,
    );
  }

  void _stopSimulation() {
    _simTimer?.cancel();
    _simTimer = null;
    if (!_simulating) return;
    _simPath = null;
    _simPathFor = null;
    _simPathMeters = 0;
    _simRouting = false;
    if (mounted) setState(() => _simulating = false);
  }

  /// The planner start used for the map's first leg while there is no fix.
  ({double latitude, double longitude})? get _routeOrigin {
    if (_simulating && _simLatitude != null && _simLongitude != null) {
      return (latitude: _simLatitude!, longitude: _simLongitude!);
    }
    final prefs = PlannerStore.instance.preferences;
    return (latitude: prefs.startLat, longitude: prefs.startLon);
  }

  /// Gas stations close to the planned route, ordered by how far ahead they
  /// sit. Computed against the straight chords between the origin and the
  /// stops — the district is small enough that a station within the corridor
  /// of those lines is on the drive — so the strip never flickers or waits on
  /// a routing request.
  List<RouteFuelStop> get _nearRouteFuelStops {
    final stations = [
      for (final destination in AppStore.instance.destinations)
        if (destination.isGasStation) destination,
    ];
    if (stations.isEmpty) return const [];
    final path = <({double latitude, double longitude})>[];
    final origin = _routeOrigin;
    if (origin != null) path.add(origin);
    for (final stop in _mapStops) {
      if (!stop.latitude.isNaN && !stop.longitude.isNaN) {
        path.add((latitude: stop.latitude, longitude: stop.longitude));
      }
    }
    if (path.length < 2) return const [];
    return fuelStopsNearRoute(path: path, stations: stations);
  }

  // --- Session ---------------------------------------------------------------

  Trip? get _selectedPlan => PlannerStore.instance.selectedPlan;

  /// Stops to track, in planner order.
  ///
  /// The trip selected in the Planner wins; otherwise the generated itinerary
  /// is used, and finally the places currently picked.
  List<Destination> get _planAttractions {
    final plan = _selectedPlan;
    if (plan != null && plan.stops.isNotEmpty) {
      return plan.destinations;
    }
    final itinerary = PlannerStore.instance.itinerary;
    if (itinerary != null && itinerary.stops.isNotEmpty) {
      final catalog = AppStore.instance;
      return [
        for (final stop in itinerary.stops)
          catalog.destinationById('destination-${stop.destinationId}') ??
              Destination(
                id: 'destination-${stop.destinationId}',
                name: stop.name,
                category: stop.category,
                town: stop.town,
                description: stop.description,
                latitude: stop.latitude,
                longitude: stop.longitude,
              ),
      ];
    }
    final picks = PlannerStore.instance.selectedAttractions;
    if (picks.isNotEmpty) return picks;
    // The demo state: with nothing picked or saved, the first catalogue
    // destinations stand in for the route — the same stops the simulated
    // session drives (see `_sessionStops`), so map, strip, and demo agree.
    return AppStore.instance.destinations.take(3).toList();
  }

  /// Stops this session must reach: the trip's itinerary, or the planner plan.
  List<SessionStop> get _sessionStops {
    final itinerary = widget.itinerary;
    if (itinerary != null && itinerary.isNotEmpty) {
      return [
        for (final destination in itinerary)
          SessionStop(
            name: destination.name,
            latitude: destination.latitude,
            longitude: destination.longitude,
            destinationId: destination.id,
          ),
      ];
    }
    // An explicit "Navigate here" from Explore outranks the saved planner
    // route: the Traveler asked to track that one place.
    final destination = _destination;
    if (_destinationId != null && destination != null) {
      return [
        SessionStop(
          name: destination.name,
          latitude: destination.latitude,
          longitude: destination.longitude,
          destinationId: destination.id,
        ),
      ];
    }
    final plannedRoute = _planAttractions;
    if (plannedRoute.isNotEmpty) {
      return [
        for (final attraction in plannedRoute)
          SessionStop(
            name: attraction.name,
            latitude: attraction.latitude,
            longitude: attraction.longitude,
            destinationId: attraction.id,
          ),
      ];
    }
    // A demo still needs somewhere to go before the Traveler saves a plan.
    // Use the server's approved catalogue rather than bundling sample stops.
    final catalog = AppStore.instance.destinations;
    if (catalog.isNotEmpty) {
      return [
        for (final place in catalog.take(3))
          SessionStop(
            name: place.name,
            latitude: place.latitude,
            longitude: place.longitude,
            destinationId: place.id,
          ),
      ];
    }
    if (destination == null) return const [];
    return [
      SessionStop(
        name: destination.name,
        latitude: destination.latitude,
        longitude: destination.longitude,
        destinationId: destination.id,
      ),
    ];
  }

  SessionStop? get _currentStop {
    final stops = _sessionStops;
    return _stopIndex < stops.length ? stops[_stopIndex] : null;
  }

  void _feedSession(GpsFix fix) {
    if (!_recording || _paused) return;
    _recorder.add(fix);
    if (!_demoSession) {
      _queue.add(_recorder.points.last);
      if (_queue.length >= _flushEvery) unawaited(_flushPoints());
    }

    final stop = _currentStop;
    if (stop == null) return;
    final arrived = _detector.add(
      fix: fix,
      latitude: stop.latitude,
      longitude: stop.longitude,
    );
    if (arrived && _pending == null) unawaited(_onArrived(stop, fix));
  }

  /// Confirms a dwell from the last fix — a parked phone stops reporting moves.
  void _tickArrival() {
    if (!mounted || !_recording || _paused || _busy || _pending != null) return;
    final stop = _currentStop;
    if (stop == null || !_detector.tick()) return;
    final fix = _usableFix(_gpsFix);
    if (fix != null) unawaited(_onArrived(stop, fix));
  }

  Future<void> _startSession() async {
    final stops = _sessionStops;
    if (stops.isEmpty) {
      showAppSnack(context, 'Pick a trip in the Planner first.');
      return;
    }
    final vehicleId = _activeVehicle.serverId;
    if (vehicleId == null && !_simulating) {
      showAppSnack(
        context,
        'This vehicle is not in the oneVenture catalog yet. Pick another '
        'vehicle in the Planner.',
      );
      return;
    }
    final fix = _usableFix(_gpsFix);
    if (fix == null) {
      showAppSnack(context, 'Waiting for the first GPS fix.');
      return;
    }
    _originFix ??= fix;
    setState(() => _busy = true);
    final opened = await _openSegment(stops.first, fix);
    if (!mounted) return;
    final demo = !opened && _simulating;
    if (demo) _beginLocalSegment(fix);
    setState(() {
      _busy = false;
      _recording = opened || demo;
      _demoSession = demo;
      _paused = false;
      _awaitingContinue = false;
      _awaitingDeparture = false;
      _departureFix = null;
      _stopIndex = 0;
      _sequence = opened || demo ? 1 : 0;
      _savedSegments = 0;
    });
  }

  /// Seeds the recorder when a simulated session has no server row. The map,
  /// arrival detector, and stop progression all run exactly as they do for a
  /// real one.
  void _beginLocalSegment(GpsFix fix) {
    _segmentId = null;
    _openClientId = null;
    _openVehicleId = _activeVehicle.serverId;
    _openStartLat = fix.latitude;
    _openStartLon = fix.longitude;
    _openPlannedKm = _remainingKmTo(_currentStop ?? _sessionStops.first);
    _openDestinationId = _destinationServerId(
      _currentStop ?? _sessionStops.first,
    );
    _detector.reset();
    _recorder.reset();
    _recorder.begin(fix);
    _queue.clear();
  }

  Future<bool> _openSegment(SessionStop stop, GpsFix fix) async {
    final vehicleId = _activeVehicle.serverId;
    if (vehicleId == null) {
      if (!_simulating) {
        showAppSnack(
          context,
          'This vehicle is not in the oneVenture catalog yet. Pick another '
          'vehicle in the Planner.',
        );
      }
      return false;
    }
    final clientId = _uuidV4();
    final planned = _remainingKmTo(stop);
    final destinationId = _destinationServerId(stop);
    try {
      final data = await ApiClient.instance.startTripSegment(
        clientSegmentId: clientId,
        vehicleId: vehicleId,
        startLat: fix.latitude,
        startLon: fix.longitude,
        tripId: int.tryParse(widget.tripId ?? ''),
        destinationId: destinationId,
        sequenceNo: _sequence + 1,
        endName: stop.name,
        endLat: stop.latitude,
        endLon: stop.longitude,
        plannedDistanceKm: planned,
      );
      _segmentId = (data['segment_id'] as num).toInt();
      _openClientId = clientId;
      _openVehicleId = vehicleId;
      _openStartLat = fix.latitude;
      _openStartLon = fix.longitude;
      _openPlannedKm = planned;
      _openDestinationId = destinationId;
      _detector.reset();
      _recorder.reset();
      _recorder.begin(fix);
      _queue
        ..clear()
        ..add(_recorder.points.last);
      return true;
    } on ApiException catch (error) {
      if (mounted && !_simulating) showAppSnack(context, error.message);
      return false;
    }
  }

  Future<void> _flushPoints() async {
    final id = _segmentId;
    if (id == null || _queue.isEmpty) return;
    final batch = List<Map<String, dynamic>>.from(_queue);
    try {
      await ApiClient.instance.addTripSegmentPoints(id, batch);
      _queue.removeRange(0, batch.length);
    } on ApiException {
      // Keeps the batch queued for the next attempt or the finish call.
    }
  }

  /// Saves the reached segment and advances the route without interrupting the
  /// Traveler.
  Future<void> _onArrived(SessionStop stop, GpsFix fix) async {
    if (_busy || _pending != null) return;
    setState(() {
      _busy = true;
      _recording = false;
      _paused = false;
    });
    _recorder.add(fix);
    if (!_demoSession) _queue.add(_recorder.points.last);

    final efficiency = _efficiencyFor(_openVehicleId);
    final pending = PendingFuelConfirmation(
      clientSegmentId: _openClientId ?? _uuidV4(),
      segmentId: _segmentId,
      tripId: int.tryParse(widget.tripId ?? ''),
      destinationId: _openDestinationId,
      vehicleId: _openVehicleId ?? _activeVehicle.serverId ?? 0,
      stopName: stop.name,
      stopIndex: _stopIndex,
      sequenceNo: _sequence,
      startLat: _openStartLat ?? fix.latitude,
      startLon: _openStartLon ?? fix.longitude,
      endLat: stop.latitude,
      endLon: stop.longitude,
      plannedDistanceKm: _openPlannedKm,
      distanceKm: _recorder.distanceKm,
      efficiencyKmPerL: efficiency,
      estimatedFuelL: estimateFuelLiters(_recorder.distanceKm, efficiency),
      accuracyM: fix.accuracyM < 0 ? null : fix.accuracyM,
      arrivedAt: DateTime.now(),
      saved: _demoSession,
    );

    // A demo session has no server row: finish the stop locally so the route
    // still progresses all the way to the last destination.
    if (_demoSession) {
      setState(() => _busy = false);
      _finishStop(pending, const {});
      return;
    }

    setState(() {
      _awaitingContinue = false;
      _awaitingDeparture = false;
    });
    // Written before the network call so a crash cannot lose the arrival. It
    // is not shown as a card unless the save actually fails.
    await _pendingStore.save(pending);

    final error = await _ensureSaved(pending);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      // The segment is not saved yet, so keep the pending card for an explicit
      // retry rather than dropping the arrival.
      setState(() => _pending = pending);
      showAppSnack(context, 'Reached ${stop.name}. Save queued: $error');
      return;
    }
    // Saved automatically: advance the trip without asking for anything.
    final completed = _pending;
    if (completed == null) return;
    _finishStop(completed, const {});
  }

  /// Ensures the segment row is closed on the server, replaying the start with
  /// the same client id when the first response was lost.
  Future<String?> _ensureSaved(PendingFuelConfirmation pending) async {
    if (pending.vehicleId <= 0) return 'No vehicle is set for this trip.';
    final points = List<Map<String, dynamic>>.from(_queue);
    try {
      var id = pending.segmentId;
      if (id == null) {
        final started = await ApiClient.instance.startTripSegment(
          clientSegmentId: pending.clientSegmentId,
          vehicleId: pending.vehicleId,
          startLat: pending.startLat,
          startLon: pending.startLon,
          tripId: pending.tripId,
          destinationId: pending.destinationId,
          sequenceNo: pending.sequenceNo,
          endName: pending.stopName,
          endLat: pending.endLat,
          endLon: pending.endLon,
          plannedDistanceKm: pending.plannedDistanceKm,
        );
        id = (started['segment_id'] as num).toInt();
      }
      final row = await ApiClient.instance.finishTripSegment(
        id,
        status: 'completed',
        endLat: pending.endLat,
        endLon: pending.endLon,
        gpsDistanceKm: pending.distanceKm,
        accuracyM: pending.accuracyM,
        points: points,
      );
      _queue.clear();
      _segmentId = null;
      final merged = pending.mergeServer(row);
      if (mounted) setState(() => _pending = merged);
      await _pendingStore.save(merged);
      return null;
    } on ApiException catch (error) {
      return error.message;
    }
  }

  void _finishStop(
    PendingFuelConfirmation pending,
    Map<String, dynamic> row,
  ) {
    final confirmed = (row['confirmed_fuel_l'] as num?)?.toDouble();
    final liters = confirmed ?? pending.estimatedFuelL;
    final nextIndex = pending.stopIndex + 1;
    final more = nextIndex < _sessionStops.length;
    final fix = _usableFix(_gpsFix);
    // The demo has nowhere left to move once the last stop is reached.
    if (!more) {
      _simTimer?.cancel();
      _simTimer = null;
    }
    setState(() {
      _pending = null;
      _savedSegments += 1;
      _stopIndex = nextIndex;
      _awaitingContinue = more;
      _awaitingDeparture = more;
      _departureFix = fix;
      _recording = false;
      _paused = false;
      _detector.reset();
      _recorder.reset();
      if (!more) {
        _simulating = false;
        _demoSession = false;
      }
    });
    unawaited(_pendingStore.clear());

    final tripId = widget.tripId;
    if (!more && tripId != null && AppStore.instance.tripById(tripId) != null) {
      AppStore.instance.setTripStatus(tripId, TripStatus.completed);
    }

    final saved =
        ' · ${confirmed == null ? 'estimated ' : ''}${TripEstimator.litres(liters)}';
    final message = more
        ? '${pending.stopName} saved$saved. Next: ${_currentStop?.name}.'
        : '${pending.stopName} saved$saved. Trip finished.';
    showAppSnack(context, message);
  }

  /// Retries a save that failed earlier, then advances. Used by the pending
  /// card when an arrival was not finished.
  Future<void> _finishPending() async {
    final pending = _pending;
    if (pending == null || _busy) return;
    setState(() => _busy = true);
    final error = await _ensureSaved(pending);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      showAppSnack(context, 'Still not saved: $error');
      return;
    }
    final completed = _pending;
    if (completed == null) return;
    _finishStop(completed, const {});
  }

  Future<void> _restorePending() async {
    final pending = await _pendingStore.load();
    if (pending == null || !mounted) return;
    setState(() {
      _pending = pending;
      _stopIndex = pending.stopIndex;
      _sequence = pending.sequenceNo;
      _recording = false;
      _awaitingContinue = false;
      _awaitingDeparture = false;
    });
  }

  void _maybeDepart(GpsFix fix) {
    if (!_awaitingDeparture || _busy || _pending != null) return;
    final from = _departureFix;
    if (from == null || distanceMeters(from, fix) < 120) return;
    _awaitingDeparture = false;
    unawaited(_continueToNext());
  }

  Future<void> _continueToNext() async {
    final stop = _currentStop;
    final fix = _usableFix(_gpsFix);
    if (stop == null || _busy) return;
    if (fix == null) {
      showAppSnack(context, 'Waiting for the first GPS fix.');
      return;
    }
    setState(() => _busy = true);
    final opened = await _openSegment(stop, fix);
    if (!mounted) return;
    // A simulated session has no server row. When the backend cannot open the
    // next leg, keep the demo going locally so the route still reaches the end.
    final demo = !opened && _simulating;
    if (demo) _beginLocalSegment(fix);
    setState(() {
      _busy = false;
      if (opened || demo) {
        _demoSession = demo || _demoSession;
        _sequence += 1;
        _awaitingContinue = false;
        _awaitingDeparture = false;
        _departureFix = null;
        _recording = true;
        _paused = false;
      }
    });
  }

  /// Closes the open segment. `interrupted` keeps the partial track instead of
  /// pretending the destination was reached.
  Future<void> _closeSegment({
    required String status,
    double? endLat,
    double? endLon,
  }) async {
    final id = _segmentId;
    final pending = List<Map<String, dynamic>>.from(_queue);
    _queue.clear();
    _segmentId = null;
    if (id == null) return;
    try {
      await ApiClient.instance.finishTripSegment(
        id,
        status: status,
        endLat: endLat,
        endLon: endLon,
        gpsDistanceKm: _recorder.distanceKm,
        points: pending,
      );
    } on ApiException catch (error) {
      if (mounted) {
        showAppSnack(context, 'Could not save this segment: ${error.message}');
      }
    }
  }

  Future<void> _stopSession() async {
    _simTimer?.cancel();
    _simTimer = null;
    setState(() {
      _busy = true;
      _simulating = false;
    });
    final fix = _usableFix(_gpsFix);
    await _closeSegment(
      status: 'interrupted',
      endLat: fix?.latitude,
      endLon: fix?.longitude,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _recording = false;
      _paused = false;
      _demoSession = false;
      _awaitingContinue = false;
      _awaitingDeparture = false;
      _departureFix = null;
      _sequence = 0;
    });
  }

  /// The vehicle the planner is budgeting for.
  ///
  /// The planner now stores a real catalog vehicle, so this resolves the same
  /// row the segment endpoint records. A missing catalog still degrades to the
  /// selected profile instead of dead-ending tracking.
  Vehicle get _activeVehicle {
    final planned = PlannerStore.instance.preferences.vehicle;
    final vehicles = AppStore.instance.vehicles;
    if (planned != null) {
      for (final vehicle in vehicles) {
        if (vehicle.id == planned.id) return vehicle;
      }
      for (final vehicle in vehicles) {
        if (_vehicleType(vehicle) == _vehicleType(planned)) return vehicle;
      }
    }
    for (final vehicle in vehicles) {
      if (vehicle.serverId != null) return vehicle;
    }
    if (vehicles.isNotEmpty) return vehicles.first;
    return planned ??
        const Vehicle(
          id: '',
          type: 'Vehicle',
          fuelType: FuelType.gasoline,
          ratedKmPerLitre: 0,
        );
  }

  /// The body-type slug a catalog row uses, falling back to its id for the
  /// small local fixture lists used by tests.
  static String _vehicleType(Vehicle vehicle) =>
      vehicle.vehicleType.isNotEmpty ? vehicle.vehicleType : vehicle.id;

  double _efficiencyFor(int? vehicleServerId) {
    if (vehicleServerId != null) {
      for (final vehicle in AppStore.instance.vehicles) {
        if (vehicle.serverId == vehicleServerId) return vehicle.ratedKmPerLitre;
      }
    }
    return _activeVehicle.ratedKmPerLitre;
  }

  int? _destinationServerId(SessionStop stop) {
    final id = stop.destinationId;
    if (id == null) return null;
    final parsed = int.tryParse(id.replaceFirst('destination-', ''));
    if (parsed != null) return parsed;
    // Planner stops use the shared destination slug; the catalog row knows
    // the backend primary key those slugs map to.
    return AppStore.instance.destinationById(id)?.serverId;
  }

  /// Random RFC 4122 v4 id. Sent as the segment's idempotency key, so a retried
  /// start returns the same row instead of writing a second one.
  static String _uuidV4() {
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  double? _remainingKmTo(SessionStop stop) {
    final fix = _originFix ?? _gpsFix;
    if (fix == null) return null;
    final target = GpsFix(
      latitude: stop.latitude,
      longitude: stop.longitude,
      speedMps: 0,
      accuracyM: 0,
    );
    return distanceMeters(fix, target) / 1000;
  }

  // --- Estimate --------------------------------------------------------------

  Destination? get _destination {
    final id = _destinationId;
    return id == null ? null : AppStore.instance.destinationById(id);
  }

  Destination? get _currentDestination {
    final stop = _currentStop;
    if (stop != null) {
      return Destination(
        id: stop.destinationId ?? '',
        name: stop.name,
        category: '',
        town: '',
        latitude: stop.latitude,
        longitude: stop.longitude,
      );
    }
    return _destination;
  }

  /// The stop the route line leads to.
  Destination? get _mapTarget => _currentDestination;

  List<Destination> get _mapStops {
    final explicit = _destination;
    if (_destinationId != null && explicit != null) return [explicit];
    final itinerary = widget.itinerary;
    if (itinerary != null && itinerary.isNotEmpty) return itinerary;
    return _planAttractions;
  }

  /// One-line summary of what Track is following.
  String get _planSummary {
    final plan = _selectedPlan;
    if (plan != null) {
      return '${plan.stops.length} stops · '
          '${TripEstimator.distance(plan.totalDistanceKm)} · '
          '${TripEstimator.peso(plan.expense)} fuel';
    }
    final itinerary = PlannerStore.instance.itinerary;
    if (itinerary != null && itinerary.stops.isNotEmpty) {
      return '${itinerary.stops.length} stops · '
          '${TripEstimator.distance(itinerary.distanceKm)} · current plan';
    }
    final picks = PlannerStore.instance.selectedCount;
    return picks == 0
        ? 'Select a trip in the Planner to start tracking.'
        : '$picks ${picks == 1 ? 'place' : 'places'} picked · '
              'oneVenture will route them';
  }

  double? get _remainingKm {
    final destination = _currentDestination;
    final fix = _originFix ?? _gpsFix;
    if (destination == null ||
        fix == null ||
        fix.latitude.isNaN ||
        fix.longitude.isNaN) {
      return null;
    }
    final target = GpsFix(
      latitude: destination.latitude,
      longitude: destination.longitude,
      speedMps: 0,
      accuracyM: 0,
    );
    return distanceMeters(fix, target) / 1000;
  }

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    final content = SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([store, PlannerStore.instance]),
        builder: (context, _) {
          final destination = _currentDestination;
          final vehicle = _activeVehicle;
          final remaining = _remainingKm;
          final etaMin = remaining == null
              ? null
              : remaining <= 0
              ? 0
              : math.max(
                  1,
                  (remaining / TripEstimator.averageSpeedKmh * 60).round(),
                );

          final fuel = remaining != null && remaining > 0
              ? FuelEstimate.formula(
                  distanceKm: remaining,
                  vehicle: vehicle,
                  fuelPrice: store.fuelPriceFor(vehicle.fuelType),
                )
              : null;

          // Phone: one scrolling column. Desktop: a split workspace — the
          // live map and route facts stay on one side while the plan and
          // session controls scroll on the other.
          final sections = <Widget>[
              if (widget.showBack) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: AppButton(
                    label: 'Back to place',
                    icon: Icons.arrow_back_rounded,
                    variant: ButtonVariant.ghost,
                    tooltip: 'Back to place',
                    expand: false,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
              ],
              AppPageHeader(
                title: 'Trip Tracking',
                subtitle: _pending != null
                    ? 'Confirm fuel · ${_pending!.stopName}'
                    : _recording
                    ? 'Stop ${math.min(_stopIndex + 1, _sessionStops.length)} '
                          'of ${_sessionStops.length}'
                    : _sessionStops.isEmpty
                    ? 'Pick a trip in the Planner'
                    : destination == null
                    ? 'Choose a destination to track'
                    : 'Heading to ${destination.name}',
                trailing: _GpsStatusDot(
                  denied: _gpsDenied,
                  live: _gpsFix != null && !_gpsFix!.latitude.isNaN,
                  simulating: _simulating,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              // Track no longer picks a destination or a vehicle itself: it
              // follows the planner's saved plan or the current picks.
              if (PlannerStore.instance.savedPlans.isEmpty &&
                  _mapStops.isEmpty) ...[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.route_rounded,
                            size: 19,
                            color: context.appColors.primary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'No trip to track yet',
                              style: context.text.bodyStrong,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Choose destinations and build a trip in the Planner, '
                        'then come back here to follow the route.',
                        style: context.text.caption,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppButton(
                        label: 'Open planner',
                        icon: Icons.travel_explore_rounded,
                        variant: ButtonVariant.secondary,
                        onTap: () => AppNav.instance.go(AppNav.planner),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ] else ...[
                AppCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.bookmark_rounded,
                            size: 18,
                            color: context.appColors.primary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                                                                _selectedPlan?.name ?? 'No trip selected',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.bodyStrong,
                            ),
                          ),
                          TextButton(
                            onPressed: () => AppNav.instance.go(AppNav.planner),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Open'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(_planSummary, style: context.text.captionMuted),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (_pending != null) ...[
                _PendingFuelCard(
                  pending: _pending!,
                  busy: _busy,
                  onRetry: _finishPending,
                ),
                const SizedBox(height: AppSpacing.md),
              ] else
                _SessionCard(
                  recording: _recording,
                  paused: _paused,
                  busy: _busy,
                  awaitingContinue: _awaitingContinue,
                  simulating: _simulating,
                  saved: _savedSegments,
                  stopName: _currentStop?.name,
                  onStart: _startSession,
                  onSimulate: _startSimulation,
                  onPause: () => setState(() => _paused = true),
                  onResume: () => setState(() => _paused = false),
                  onContinue: _continueToNext,
                  onStop: _stopSession,
                ),
              const SizedBox(height: AppSpacing.md),
              RouteMapCard(
                gpsFix: _gpsFix,
                stops: _mapStops,
                destination: _mapTarget,
                origin: _routeOrigin,
                fallbackToStraight: true,
                fuelStops: _nearRouteFuelStops,
              ),
              if (_nearRouteFuelStops.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                _FuelStopsCard(stops: _nearRouteFuelStops),
              ],
              const SizedBox(height: AppSpacing.md),
              AppCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: TripMetricGrid(
                  minColumnWidth: 100,
                  metrics: [
                    TripMetric(
                      label: 'Remaining',
                      value: remaining == null
                          ? '—'
                          : TripEstimator.distance(remaining),
                      icon: Icons.route_rounded,
                      valueColor: context.appColors.coral,
                    ),
                    TripMetric(
                      label: 'ETA',
                      value: etaMin == null
                          ? '—'
                          : TripEstimator.duration(etaMin),
                      icon: Icons.schedule_rounded,
                      valueColor: context.appColors.primary,
                    ),
                    if (fuel != null)
                      TripMetric.fuel(
                        litres: fuel.liters,
                        cost: fuel.cost,
                        label: 'Fuel to arrive',
                      )
                    else
                      TripMetric(
                        label: 'Fuel to arrive',
                        value: '—',
                        icon: Icons.local_gas_station_rounded,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (!_simulating && _gpsDenied)
                _GpsNotice(
                  message:
                      'Location permission is off. Enable it in system settings '
                      'to see your position and the route line.',
                  actionLabel: 'Try again',
                  onAction: _startGps,
                )
              else if (!_simulating && _gpsFix == null)
                _GpsNotice(
                  message: _gpsStarting
                      ? 'Waiting for the first GPS fix…'
                      : 'No position yet. Move into the open and try again, '
                            'or run the simulated trip.',
                  actionLabel: 'Refresh',
                  onAction: _startGps,
                ),
            ];

          final compact = !context.isExpanded;
          final Widget body;
          if (compact) {
            body = ListView(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.lg,
                AppSpacing.screenH,
                widget.showBack
                    ? AppSpacing.xxl
                    : AppSpacing.bottomNavClearance,
              ),
              children: sections,
            );
          } else {
            // The map workspace begins at the RouteMapCard; everything up to
            // it (and the GPS notices after the metrics) is plan/session
            // content.
            var mapStart = sections.indexWhere((w) => w is RouteMapCard);
            if (mapStart < 0) mapStart = sections.length;
            var metricsEnd = sections.length;
            for (var i = mapStart; i < sections.length; i++) {
              if (sections[i] is _GpsNotice) {
                metricsEnd = i;
                break;
              }
            }
            body = ContentClamp(
              maxWidth: ContentWidth.wide,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.screenH,
                        AppSpacing.lg,
                        AppSpacing.md,
                        AppSpacing.xxl,
                      ),
                      children: sections.sublist(mapStart, metricsEnd),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.lg,
                        AppSpacing.screenH,
                        AppSpacing.xxl,
                      ),
                      children: [
                        ...sections.sublist(0, mapStart),
                        ...sections.sublist(metricsEnd),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          return body;
        },
      ),
    );

    if (!widget.showBack) return content;
    return Scaffold(backgroundColor: context.appColors.background, body: content);
  }
}

/// Recording controls and progress for the current session.
class _SessionCard extends StatelessWidget {
  final bool recording;
  final bool paused;
  final bool busy;
  final bool awaitingContinue;
  final bool simulating;
  final int saved;
  final String? stopName;

  final VoidCallback onStart;
  final VoidCallback onSimulate;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onContinue;
  final VoidCallback onStop;

  const _SessionCard({
    required this.recording,
    required this.paused,
    required this.busy,
    required this.awaitingContinue,
    required this.simulating,
    required this.saved,
    required this.stopName,
    required this.onStart,
    required this.onSimulate,
    required this.onPause,
    required this.onResume,
    required this.onContinue,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    if (!recording && !awaitingContinue) {
      final finished = saved > 0;
      return AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  finished
                      ? Icons.check_circle_rounded
                      : simulating
                      ? Icons.science_rounded
                      : Icons.route_rounded,
                  size: 16,
                  color: finished
                      ? context.appColors.green
                      : simulating
                      ? context.appColors.primary
                      : context.appColors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    finished
                        ? 'Trip finished'
                        : simulating
                        ? 'Simulation running'
                        : 'Tracking is off',
                    style: context.text.body,
                  ),
                ),
                if (finished) Text('$saved saved', style: context.text.caption),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (simulating)
              AppButton(
                label: 'Stop simulation',
                icon: Icons.stop_rounded,
                variant: ButtonVariant.secondary,
                onTap: onStop,
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: finished ? 'New trip' : 'Start trip',
                      icon: Icons.play_arrow_rounded,
                      busy: busy,
                      onTap: onStart,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: AppButton(
                      label: 'Simulate',
                      icon: Icons.science_rounded,
                      variant: ButtonVariant.secondary,
                      onTap: onSimulate,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Simulation moves a demo position along the route, so tracking '
                'still works without driving or a location signal.',
                style: context.text.captionMuted,
              ),
            ],
          ],
        ),
      );
    }

    final status = awaitingContinue
        ? 'Next: ${stopName ?? '—'}'
        : paused
        ? 'Paused'
        : simulating
        ? 'Simulating to ${stopName ?? '—'}'
        : 'Recording to ${stopName ?? '—'}';

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                awaitingContinue
                    ? Icons.flag_rounded
                    : paused
                    ? Icons.pause_circle_outline_rounded
                    : simulating
                    ? Icons.science_rounded
                    : Icons.fiber_manual_record_rounded,
                size: 16,
                color: awaitingContinue
                    ? context.appColors.green
                    : paused
                    ? context.appColors.amber
                    : simulating
                    ? context.appColors.primary
                    : context.appColors.coral,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(status, style: context.text.body)),
              if (simulating) ...[
                const AppBadge(
                  label: 'Demo',
                  tone: BadgeTone.accent,
                  icon: Icons.science_rounded,
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Text('$saved saved', style: context.text.caption),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (awaitingContinue)
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Continue',
                    icon: Icons.arrow_forward_rounded,
                    busy: busy,
                    onTap: onContinue,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: 'Stop',
                    icon: Icons.stop_rounded,
                    variant: ButtonVariant.secondary,
                    onTap: onStop,
                  ),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: paused ? 'Resume' : 'Pause',
                    icon: paused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    variant: ButtonVariant.secondary,
                    onTap: paused ? onResume : onPause,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: 'Stop',
                    icon: Icons.stop_rounded,
                    variant: ButtonVariant.secondary,
                    busy: busy,
                    onTap: onStop,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// An arrival whose segment save/retry is still owed.
class _PendingFuelCard extends StatelessWidget {
  final PendingFuelConfirmation pending;
  final bool busy;
  final VoidCallback onRetry;

  const _PendingFuelCard({
    required this.pending,
    required this.busy,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: context.appColors.amber.withValues(alpha: 0.08),
      borderColor: context.appColors.amber.withValues(alpha: 0.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flag_rounded, size: 18, color: context.appColors.amber),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Arrival not finished yet',
                  style: context.text.bodyStrong,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${pending.stopName} · '
            '${TripEstimator.litres(pending.estimatedFuelL)} estimated',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            pending.saved
                ? 'The stop was not advanced after the save. Continue when ready.'
                : 'The save did not complete. Retry it before the next leg.',
            style: context.text.captionMuted,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: 'Retry save',
            icon: Icons.refresh_rounded,
            busy: busy,
            minHeight: 44,
            onTap: onRetry,
          ),
        ],
      ),
    );
  }
}

class _GpsStatusDot extends StatelessWidget {
  final bool denied;
  final bool live;
  final bool simulating;

  const _GpsStatusDot({
    required this.denied,
    required this.live,
    this.simulating = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppBadge(
      label: simulating
          ? 'Simulated'
          : denied
          ? 'GPS off'
          : live
          ? 'GPS live'
          : 'Locating…',
      icon: simulating
          ? Icons.science_rounded
          : denied
          ? Icons.gps_off_rounded
          : Icons.gps_fixed_rounded,
      tone: simulating
          ? BadgeTone.accent
          : denied
          ? BadgeTone.warning
          : live
          ? BadgeTone.success
          : BadgeTone.neutral,
    );
  }
}

/// GPS permission notice.
class _GpsNotice extends StatelessWidget {
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  const _GpsNotice({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: context.appColors.amber.withValues(alpha: 0.08),
      borderColor: context.appColors.amber.withValues(alpha: 0.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.location_off_outlined,
                size: 18,
                color: context.appColors.amber,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(message, style: context.text.caption)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: actionLabel,
            icon: Icons.refresh_rounded,
            variant: ButtonVariant.secondary,
            minHeight: 40,
            onTap: onAction,
          ),
        ],
      ),
    );
  }
}

/// Quiet fuel-strip: the gas stations that sit along the planned route, with
/// the pump price of the next one compared against the station after it.
///
/// Deliberately **not** a popup — it is a normal card in the scroll, and it
/// disappears entirely when no station is near the route, so it can inform
/// without interrupting.
class _FuelStopsCard extends StatelessWidget {
  final List<RouteFuelStop> stops;

  const _FuelStopsCard({required this.stops});

  @override
  Widget build(BuildContext context) {
    assert(stops.isNotEmpty);
    final first = stops.first;
    final price = AppStore.instance.stationPriceFor(first.station);
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.local_gas_station_rounded,
                size: 16,
                color: context.appColors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text('Fuel along the route', style: context.text.label)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Next · ${first.station.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${first.station.town.isEmpty ? 'On the route' : first.station.town}'
                      ' · ${TripEstimator.distance(first.alongMeters / 1000)} ahead',
                      style: context.text.captionMuted,
                    ),
                  ],
                ),
              ),
              if (price != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '₱${price.toStringAsFixed(2)} / L',
                  style: context.text.bodyStrong.copyWith(
                    color: context.appColors.primary,
                  ),
                ),
              ],
            ],
          ),
          if (stops.length > 1) ...[
            const SizedBox(height: AppSpacing.sm),
            _NextStationComparison(leading: first, following: stops[1]),
          ],
          if (stops.length > 3) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              '+${stops.length - 3} more along the route',
              style: context.text.captionMuted,
            ),
          ],
        ],
      ),
    );
  }
}

/// One line comparing the next station's pump price with the one after it.
class _NextStationComparison extends StatelessWidget {
  final RouteFuelStop leading;
  final RouteFuelStop following;

  const _NextStationComparison({required this.leading, required this.following});

  @override
  Widget build(BuildContext context) {
    final leadingPrice = AppStore.instance.stationPriceFor(leading.station);
    final followingPrice = AppStore.instance.stationPriceFor(following.station);
    final text = leadingPrice == null || followingPrice == null
        ? 'Then ${following.station.name} · '
            '${TripEstimator.distance(following.alongMeters / 1000)} ahead'
        : _comparisonText(leadingPrice, followingPrice);
    final cheaper = (leadingPrice ?? 0) < (followingPrice ?? 0);
    return Text(
      text,
      style: context.text.caption.copyWith(
        color: leadingPrice != null &&
                followingPrice != null &&
                cheaper
            ? context.appColors.green
            : null,
      ),
    );
  }

  String _comparisonText(double leadingPrice, double followingPrice) {
    final followingLabel =
        '${following.station.name} (${TripEstimator.distance(following.alongMeters / 1000)} ahead)';
    final difference = followingPrice - leadingPrice;
    if (difference.abs() < 0.005) {
      return 'Same price as $followingLabel';
    }
    final cents = difference.abs().toStringAsFixed(2);
    return difference > 0
        ? '₱$cents/L cheaper than $followingLabel'
        : '₱$cents/L pricier than $followingLabel';
  }
}
