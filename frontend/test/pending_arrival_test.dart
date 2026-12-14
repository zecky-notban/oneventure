import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/data/pending_arrival.dart';

PendingFuelConfirmation _pending({bool saved = false}) => PendingFuelConfirmation(
      clientSegmentId: '2a5c9c1e-0000-4000-8000-000000000001',
      segmentId: 42,
      tripId: 7,
      destinationId: 3,
      vehicleId: 11,
      stopName: 'Vigan Cathedral',
      stopIndex: 1,
      sequenceNo: 2,
      startLat: 17.5747,
      startLon: 120.3869,
      endLat: 17.5891,
      endLon: 120.3897,
      plannedDistanceKm: 2.4,
      distanceKm: 2.1,
      efficiencyKmPerL: 12.5,
      estimatedFuelL: 0.168,
      accuracyM: 8.0,
      arrivedAt: DateTime.utc(2026, 11, 30, 8, 15),
      saved: saved,
    );

void main() {
  test('a pending arrival survives a JSON round trip', () {
    final restored = PendingFuelConfirmation.fromJson(_pending().toJson());

    expect(restored.clientSegmentId, '2a5c9c1e-0000-4000-8000-000000000001');
    expect(restored.segmentId, 42);
    expect(restored.stopName, 'Vigan Cathedral');
    expect(restored.stopIndex, 1);
    expect(restored.sequenceNo, 2);
    expect(restored.distanceKm, closeTo(2.1, 1e-9));
    expect(restored.estimatedFuelL, closeTo(0.168, 1e-9));
    expect(restored.accuracyM, 8.0);
    expect(restored.arrivedAt, DateTime.utc(2026, 11, 30, 8, 15));
    expect(restored.saved, isFalse);
  });

  test('server numbers replace the local ones', () {
    final merged = _pending().mergeServer({
      'segment_id': 99,
      'status': 'completed',
      'gps_distance_km': 2.35,
      'vehicle_efficiency': 12.5,
      'estimated_fuel_l': 0.188,
    });

    expect(merged.segmentId, 99);
    expect(merged.saved, isTrue);
    expect(merged.distanceKm, closeTo(2.35, 1e-9));
    expect(merged.estimatedFuelL, closeTo(0.188, 1e-9));
    expect(merged.stopName, 'Vigan Cathedral');
  });

  test('the store keeps one pending arrival until it is cleared', () async {
    final store = PendingArrivalStore();
    await store.clear();
    expect(await store.load(), isNull);

    await store.save(_pending());
    final loaded = await store.load();
    expect(loaded?.segmentId, 42);
    expect(loaded?.saved, isFalse);

    await store.clear();
    expect(await store.load(), isNull);
  });
}
