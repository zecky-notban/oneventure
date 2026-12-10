import 'dart:async';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';

/// One GPS reading, simplified for the app's needs.
class GpsFix {
  final double latitude;
  final double longitude;

  /// Metres per second, as reported by the OS. Negative when unknown.
  final double speedMps;

  /// Horizontal accuracy radius in metres. Used to decide how much to trust
  /// the fix when snapping to roads or calculating speed.
  final double accuracyM;

  const GpsFix({
    required this.latitude,
    required this.longitude,
    required this.speedMps,
    required this.accuracyM,
  });

  double get speedKmh => speedMps * 3.6;
}

/// Turns the OS GPS stream into something the UI can consume.
///
/// There is no network component and no map SDK behind this — [geolocator]
/// talks to the platform location service directly, which is free on both
/// Android and iOS and works identically offline.
///
/// The stream runs on [LocationSettings] with a distance filter of 8 m, which
/// throttles updates while stationary by simply *not delivering* positions
/// that haven't moved — the cheap battery optimisation that needs no extra
/// package or background service.
class GpsService {
  StreamSubscription<Position>? _sub;
  final _controller = StreamController<GpsFix>.broadcast();

  bool _permissionDenied = false;
  bool get permissionDenied => _permissionDenied;

  bool _serviceOff = false;
  bool get serviceOff => _serviceOff;

  /// Latest fix, kept so a late listener (e.g. a screen opened after GPS
  /// already started) gets a position immediately.
  GpsFix? _last;
  GpsFix? get last => _last;

  /// Emits a [GpsFix] on every qualifying position change.
  Stream<GpsFix> get stream => _controller.stream;

  /// Starts listening. Safe to call again — it restarts rather than doubling
  /// up, which keeps a hot-reload or tab re-entry from stacking subscriptions.
  Future<void> start() async {
    await stop();

    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    _serviceOff = !serviceEnabled;
    if (!_serviceOff) {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      _permissionDenied = permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever;
      if (!_permissionDenied) {
        // distanceFilter 8: the OS wakes the callback only when the device
        // has actually moved ~8 m, so parked cars and standing users cost
        // almost nothing.
        const settings = LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 8,
        );
        _sub = Geolocator.getPositionStream(locationSettings: settings)
            .listen((p) {
          final fix = GpsFix(
            latitude: p.latitude,
            longitude: p.longitude,
            // geolocator already defaults this to -1 when unknown.
            speedMps: p.speed,
            accuracyM: p.accuracy,
          );
          _last = fix;
          _controller.add(fix);
        });
      }
    }
    if (_serviceOff || _permissionDenied) {
      // A NaN fix tells listeners "no position available"; the UI shows its
      // disabled state rather than drawing a dot at (0, 0).
      _controller.add(const GpsFix(
        latitude: double.nan,
        longitude: double.nan,
        speedMps: -1,
        accuracyM: -1,
      ));
    }
  }

  /// One-shot position for actions that need "where am I now".
  ///
  /// Unlike [start] this opens no stream, so an Estimate button can ask once
  /// without keeping the GPS radio awake. Returns null when location is off or
  /// permission is denied, leaving the caller to explain why. A cold GPS can
  /// miss the fresh-fix budget, so a timeout falls back to the OS's last
  /// known position — showing something accurate-to-metres beats no dot at
  /// all while the stream warms up.
  Future<GpsFix?> currentPosition({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _serviceOff = true;
        return null;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _permissionDenied = true;
        return null;
      }
      try {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: timeout,
          ),
        ).timeout(timeout);
        final fix = GpsFix(
          latitude: position.latitude,
          longitude: position.longitude,
          speedMps: position.speed,
          accuracyM: position.accuracy,
        );
        _last = fix;
        return fix;
      } catch (_) {
        final last = await Geolocator.getLastKnownPosition();
        if (last == null) return null;
        final fix = GpsFix(
          latitude: last.latitude,
          longitude: last.longitude,
          speedMps: last.speed,
          accuracyM: last.accuracy,
        );
        _last ??= fix;
        return fix;
      }
    } catch (_) {
      return null;
    }
  }

  /// Stops listening; cancels the OS-level subscription so the GPS radio can
  /// power down while the app idles on a non-tracking screen.
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  /// Test seam: push a synthetic fix through the same pipeline production
  /// updates take, so widget tests can exercise the UI without platform DNA.
  void debugInject(GpsFix fix) {
    _last = fix;
    _controller.add(fix);
  }

  void dispose() {
    _sub?.cancel();
    _controller.close();
  }
}

/// Haversine distance in metres between two WGS84 points.
double distanceMeters(GpsFix a, GpsFix b) {
  const earthRadius = 6371000.0;
  final dLat = _rad(b.latitude - a.latitude);
  final dLon = _rad(b.longitude - a.longitude);
  final lat1 = _rad(a.latitude);
  final lat2 = _rad(b.latitude);
  final h = _hav(dLat) + _hav(dLon) * math.cos(lat1) * math.cos(lat2);
  return 2 * earthRadius * math.asin(math.sqrt(h).clamp(0.0, 1.0));
}

/// haversine of an angle in radians.
double _hav(double rad) {
  final s = math.sin(rad / 2);
  return s * s;
}

double _rad(double deg) => deg * math.pi / 180.0;
