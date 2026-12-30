import 'dart:async';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';

class GpsFix {
  final double latitude;
  final double longitude;

  /// m/s from the OS; negative when unknown.
  final double speedMps;

  /// Horizontal accuracy radius in metres.
  final double accuracyM;

  const GpsFix({
    required this.latitude,
    required this.longitude,
    required this.speedMps,
    required this.accuracyM,
  });

  double get speedKmh => speedMps * 3.6;
}

/// Wraps the OS location stream directly; an 8 m distance filter keeps stationary updates cheap.
class GpsService {
  StreamSubscription<Position>? _sub;
  final _controller = StreamController<GpsFix>.broadcast();

  bool _permissionDenied = false;
  bool get permissionDenied => _permissionDenied;

  bool _serviceOff = false;
  bool get serviceOff => _serviceOff;

  /// Latest fix so a late listener still gets a position immediately.
  GpsFix? _last;
  GpsFix? get last => _last;

  Stream<GpsFix> get stream => _controller.stream;

  /// Starts listening; safe to call again without stacking subscriptions.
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
        // 8 m distance filter: the OS only wakes the callback after real movement, saving battery.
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
      // NaN means no position; the UI shows its disabled state instead of a dot at (0, 0).
      _controller.add(const GpsFix(
        latitude: double.nan,
        longitude: double.nan,
        speedMps: -1,
        accuracyM: -1,
      ));
    }
  }

  /// One-shot position (no stream) with timeout fallback to the last known fix; null when location is off or denied.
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

  /// Cancels the OS subscription so the GPS radio can power down.
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  void dispose() {
    _sub?.cancel();
    _controller.close();
  }
}

double distanceMeters(GpsFix a, GpsFix b) {
  const earthRadius = 6371000.0;
  final dLat = _rad(b.latitude - a.latitude);
  final dLon = _rad(b.longitude - a.longitude);
  final lat1 = _rad(a.latitude);
  final lat2 = _rad(b.latitude);
  final h = _hav(dLat) + _hav(dLon) * math.cos(lat1) * math.cos(lat2);
  return 2 * earthRadius * math.asin(math.sqrt(h).clamp(0.0, 1.0));
}

double _hav(double rad) {
  final s = math.sin(rad / 2);
  return s * s;
}

double _rad(double deg) => deg * math.pi / 180.0;
