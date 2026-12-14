import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/data/gps_service.dart';
import 'package:oneventure/data/trip_session.dart';

GpsFix _fix(double lat, double lon, {double accuracy = 10, double speed = 0}) =>
    GpsFix(
      latitude: lat,
      longitude: lon,
      speedMps: speed,
      accuracyM: accuracy,
    );

void main() {
  group('ArrivalDetector', () {
    // ~11 m north of the target — comfortably inside the 150 m radius.
    const lat = 17.5747;
    const lon = 120.3869;

    test('needs three consecutive fixes inside the radius', () {
      final detector = ArrivalDetector(dwell: Duration.zero);
      expect(detector.add(fix: _fix(lat, lon), latitude: lat, longitude: lon),
          isFalse);
      expect(detector.add(fix: _fix(lat, lon), latitude: lat, longitude: lon),
          isFalse);
      expect(detector.add(fix: _fix(lat, lon), latitude: lat, longitude: lon),
          isTrue);
    });

    test('triggers from the wider radius while still near the stop', () {
      final detector = ArrivalDetector(dwell: Duration.zero);
      // ~111 m north: outside the old 70 m ring, inside the wider one.
      final near = _fix(lat + 0.001, lon);
      for (var i = 0; i < 3; i++) {
        expect(
          detector.add(fix: near, latitude: lat, longitude: lon),
          i == 2,
        );
      }
    });

    test('a poor-accuracy fix resets the streak', () {
      final detector = ArrivalDetector(dwell: Duration.zero);
      detector.add(fix: _fix(lat, lon), latitude: lat, longitude: lon);
      detector.add(fix: _fix(lat, lon), latitude: lat, longitude: lon);
      detector.add(
        fix: _fix(lat, lon, accuracy: 500),
        latitude: lat,
        longitude: lon,
      );
      expect(detector.hits, 0);
      expect(detector.add(fix: _fix(lat, lon), latitude: lat, longitude: lon),
          isFalse);
    });

    test('a fix outside the radius resets the streak', () {
      final detector = ArrivalDetector(dwell: Duration.zero);
      detector.add(fix: _fix(lat, lon), latitude: lat, longitude: lon);
      detector.add(fix: _fix(lat, lon), latitude: lat, longitude: lon);
      detector.add(fix: _fix(lat + 0.01, lon), latitude: lat, longitude: lon);
      expect(detector.hits, 0);
    });

    test('a dwell is required even after the streak', () {
      final detector = ArrivalDetector(dwell: const Duration(seconds: 6));
      final start = DateTime.utc(2026, 1, 1, 8);

      for (var second = 0; second < 3; second++) {
        expect(
          detector.add(
            fix: _fix(lat, lon),
            latitude: lat,
            longitude: lon,
            at: start.add(Duration(seconds: second)),
          ),
          isFalse,
        );
      }
      expect(detector.hasStreak, isTrue);
      expect(
        detector.tick(at: start.add(const Duration(seconds: 3))),
        isFalse,
      );
      expect(
        detector.tick(at: start.add(const Duration(seconds: 6))),
        isTrue,
      );
    });

    test('passing near a stop never dwells long enough', () {
      final detector = ArrivalDetector(dwell: const Duration(seconds: 6));
      final start = DateTime.utc(2026, 1, 1, 8);

      for (var second = 0; second < 3; second++) {
        detector.add(
          fix: _fix(lat, lon),
          latitude: lat,
          longitude: lon,
          at: start.add(Duration(seconds: second)),
        );
      }
      // Moved on before the dwell elapsed: the streak is discarded.
      detector.add(
        fix: _fix(lat + 0.01, lon),
        latitude: lat,
        longitude: lon,
        at: start.add(const Duration(seconds: 4)),
      );
      expect(detector.hits, 0);
      expect(
        detector.tick(at: start.add(const Duration(seconds: 20))),
        isFalse,
      );
    });

    test('NaN positions are ignored', () {
      final detector = ArrivalDetector(dwell: Duration.zero);
      expect(
        detector.add(
          fix: _fix(double.nan, double.nan),
          latitude: lat,
          longitude: lon,
        ),
        isFalse,
      );
      expect(detector.hits, 0);
    });
  });

  group('SegmentRecorder', () {
    test('accumulates distance and keeps speed/accuracy null when unknown', () {
      final recorder = SegmentRecorder();
      recorder.begin(_fix(17.5747, 120.3869));
      recorder.add(
        _fix(17.5757, 120.3869, speed: 12, accuracy: -1),
      );

      // ~111 m for 0.001 degrees of latitude.
      expect(recorder.distanceKm, closeTo(0.111, 0.01));
      expect(recorder.points, hasLength(2));
      expect(recorder.peakSpeedMps, 12);
      expect(recorder.points.last['accuracy_m'], isNull);
      expect(recorder.points.first['speed_mps'], 0);
    });

    test('reset clears points, distance, and start time', () {
      final recorder = SegmentRecorder();
      recorder.begin(_fix(17.5747, 120.3869));
      recorder.add(_fix(17.5757, 120.3869, speed: 5));
      recorder.reset();

      expect(recorder.points, isEmpty);
      expect(recorder.distanceKm, 0);
      expect(recorder.startedAt, isNull);
      expect(recorder.peakSpeedMps, 0);
    });
  });
}
