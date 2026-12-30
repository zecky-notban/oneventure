import 'package:flutter/foundation.dart';

import 'gps_service.dart';

enum TrackingStatus { idle, active, ended }

/// Accumulates real GPS fixes only; Haversine segments between accepted fixes are the traveled distance.
class TrackingSession extends ChangeNotifier {
  TrackingStatus _status = TrackingStatus.idle;
  final List<GpsFix> _path = [];
  double _traveledMeters = 0;

  TrackingStatus get status => _status;

  bool get isActive => _status == TrackingStatus.active;

  List<GpsFix> get path => List.unmodifiable(_path);

  double get traveledKm => _traveledMeters / 1000;

  GpsFix? get lastFix => _path.isEmpty ? null : _path.last;

  void start() {
    if (_status == TrackingStatus.active) return;
    _status = TrackingStatus.active;
    notifyListeners();
  }

  /// Ends the session; distance stays readable until [reset].
  void end() {
    if (_status == TrackingStatus.idle) return;
    _status = TrackingStatus.ended;
    notifyListeners();
  }

  void reset() {
    _path.clear();
    _traveledMeters = 0;
    _status = TrackingStatus.idle;
    notifyListeners();
  }

  /// Ignores NaN fixes and fixes worse than 50 m after the first, so poor fixes cannot inflate distance.
  void addFix(GpsFix fix) {
    if (fix.latitude.isNaN || fix.longitude.isNaN) return;
    final first = _path.isEmpty;
    if (!first && fix.accuracyM > 50) return;
    if (!first) {
      final previous = _path.last;
      // Stationary GPS repeats the last point; zero segment, skip the work.
      final segmentMeters = distanceMeters(previous, fix);
      if (segmentMeters > 0) _traveledMeters += segmentMeters;
    }
    _path.add(fix);
    notifyListeners();
  }
}
