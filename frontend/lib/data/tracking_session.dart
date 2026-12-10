import 'package:flutter/foundation.dart';

import 'gps_service.dart';

/// State of one tracking session.
enum TrackingStatus { idle, active, ended }

/// Accumulates the real GPS path of one tracking session and derives the
/// actual traveled distance from it.
///
/// Nothing here is simulated: distance only grows from [GpsFix] values the
/// platform location service reports, filtered to fixes with a usable fix
/// quality. Haversine segments between consecutive accepted fixes are the
/// actual distance traveled — the same measure the fuel formula is applied to.
class TrackingSession extends ChangeNotifier {
  TrackingStatus _status = TrackingStatus.idle;
  final List<GpsFix> _path = [];
  double _traveledMeters = 0;

  TrackingStatus get status => _status;

  bool get isActive => _status == TrackingStatus.active;

  /// Accepted fixes, in order.
  List<GpsFix> get path => List.unmodifiable(_path);

  /// Actual distance traveled, in kilometres.
  double get traveledKm => _traveledMeters / 1000;

  /// Latest accepted fix, or null before the first one.
  GpsFix? get lastFix => _path.isEmpty ? null : _path.last;

  /// Begins (or resumes) the session.
  void start() {
    if (_status == TrackingStatus.active) return;
    _status = TrackingStatus.active;
    notifyListeners();
  }

  /// Ends the session. The traveled distance stays readable until [reset].
  void end() {
    if (_status == TrackingStatus.idle) return;
    _status = TrackingStatus.ended;
    notifyListeners();
  }

  /// Clears the path and returns to the idle state.
  void reset() {
    _path.clear();
    _traveledMeters = 0;
    _status = TrackingStatus.idle;
    notifyListeners();
  }

  /// Feeds one GPS fix into the session.
  ///
  /// Fixes without a usable position (the NaN sentinel) are ignored. A fix
  /// whose accuracy is worse than 50 m only counts when it is the first fix,
  /// so a cold start still records the origin without letting poor fixes
  /// inflate the distance.
  void addFix(GpsFix fix) {
    if (fix.latitude.isNaN || fix.longitude.isNaN) return;
    final first = _path.isEmpty;
    if (!first && fix.accuracyM > 50) return;
    if (!first) {
      final previous = _path.last;
      // Identical fixes (the GPS repeats the last point while stationary)
      // contribute zero; skip the work.
      final segmentMeters = distanceMeters(previous, fix);
      if (segmentMeters > 0) _traveledMeters += segmentMeters;
    }
    _path.add(fix);
    notifyListeners();
  }
}
