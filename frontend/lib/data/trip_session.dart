import 'dart:math' as math;

import 'gps_service.dart';

/// A stop the tracking session has to reach, in itinerary order.
class SessionStop {
  final String name;
  final double latitude;
  final double longitude;
  final String? destinationId;

  const SessionStop({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.destinationId,
  });
}

/// Decides when a destination has genuinely been reached.
///
/// Three conditions must all hold before arrival is declared:
///
/// * [requiredFixes] consecutive accurate readings inside [radiusM], with the
///   radius widened by the fix's own accuracy (at most 30 m) so a noisy but
///   honest fix is not thrown away;
/// * the device stays there for [dwell] — driving past a place produces a few
///   hits but not a dwell, and a fix with poor accuracy resets everything;
/// * no duplicate: the caller resets the detector once it has fired.
///
/// [tick] lets the screen confirm the dwell from the last known fix, because a
/// stationary phone stops delivering updates (the OS distance filter only
/// reports movement).
class ArrivalDetector {
  final double radiusM;
  final double maxAccuracyM;
  final int requiredFixes;
  final Duration dwell;

  int _hits = 0;
  DateTime? _insideSince;

  ArrivalDetector({
    // Wide enough to fire from the destination's car park or the road beside
    // it — demanding the exact pin is unusable on the ground.
    this.radiusM = 150,
    this.maxAccuracyM = 50,
    this.requiredFixes = 3,
    this.dwell = const Duration(seconds: 6),
  });

  /// Consecutive qualifying readings so far.
  int get hits => _hits;

  /// True once enough readings have landed inside the radius (dwell aside).
  bool get hasStreak => _hits >= requiredFixes;

  /// Feed one fix; true once arrival is confirmed.
  bool add({
    required GpsFix fix,
    required double latitude,
    required double longitude,
    DateTime? at,
  }) {
    final now = at ?? DateTime.now();
    if (fix.latitude.isNaN || fix.longitude.isNaN) return false;
    if (fix.accuracyM < 0 || fix.accuracyM > maxAccuracyM) {
      reset();
      return false;
    }

    final target = GpsFix(
      latitude: latitude,
      longitude: longitude,
      speedMps: 0,
      accuracyM: 0,
    );
    final allowance = radiusM + math.min(fix.accuracyM, 30);
    if (distanceMeters(fix, target) > allowance) {
      reset();
      return false;
    }

    _insideSince ??= now;
    _hits += 1;
    return _reached(now);
  }

  /// Confirms the dwell without a new reading.
  bool tick({DateTime? at}) {
    if (!hasStreak) return false;
    return _reached(at ?? DateTime.now());
  }

  bool _reached(DateTime now) {
    if (!hasStreak) return false;
    final since = _insideSince;
    if (since == null) return false;
    return now.difference(since) >= dwell;
  }

  void reset() {
    _hits = 0;
    _insideSince = null;
  }
}

/// Estimate as a formula output: distance / vehicle efficiency.
double estimateFuelLiters(double distanceKm, double kmPerL) {
  if (distanceKm <= 0 || kmPerL <= 0) return 0;
  return distanceKm / kmPerL;
}

/// Accumulates one segment's track: points, GPS distance, and timing.
class SegmentRecorder {
  final List<Map<String, dynamic>> points = [];
  double distanceKm = 0;
  DateTime? startedAt;
  double peakSpeedMps = 0;

  double? _lastLat;
  double? _lastLon;

  bool get isEmpty => points.isEmpty;

  void begin(GpsFix fix, {DateTime? at}) {
    startedAt = at ?? DateTime.now();
    _append(fix, startedAt!);
  }

  void add(GpsFix fix, {DateTime? at}) {
    if (startedAt == null) {
      begin(fix, at: at);
      return;
    }
    if (_lastLat != null && _lastLon != null) {
      distanceKm +=
          distanceMeters(
            GpsFix(
              latitude: _lastLat!,
              longitude: _lastLon!,
              speedMps: 0,
              accuracyM: 0,
            ),
            fix,
          ) /
              1000;
    }
    _append(fix, at ?? DateTime.now());
  }

  int get durationSeconds => startedAt == null
      ? 0
      : math.max(0, DateTime.now().difference(startedAt!).inSeconds);

  void _append(GpsFix fix, DateTime when) {
    _lastLat = fix.latitude;
    _lastLon = fix.longitude;
    if (fix.speedMps > peakSpeedMps) peakSpeedMps = fix.speedMps;
    points.add({
      'recorded_at': when.toUtc().toIso8601String(),
      'latitude': fix.latitude,
      'longitude': fix.longitude,
      'speed_mps': fix.speedMps < 0 ? null : fix.speedMps,
      'accuracy_m': fix.accuracyM < 0 ? null : fix.accuracyM,
    });
  }

  void reset() {
    points.clear();
    distanceKm = 0;
    startedAt = null;
    peakSpeedMps = 0;
    _lastLat = null;
    _lastLon = null;
  }
}
