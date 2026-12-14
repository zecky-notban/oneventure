import 'local_cache.dart';

/// A destination the Traveler reached while its segment save was still owed.
///
/// Written to the device as soon as an arrival is detected, so closing or
/// restarting the app cannot lose the completed segment. A normal arrival is
/// saved and advanced immediately; this store is only replayed when that save
/// failed or the app stopped before the next leg began. It carries everything
/// needed to finish the segment again (the client id makes the replay
/// idempotent).
class PendingFuelConfirmation {
  /// Idempotency key of the segment, reused when a lost start response has to
  /// be replayed.
  final String clientSegmentId;

  /// Server segment row, once it has been opened.
  final int? segmentId;
  final int? tripId;
  final int? destinationId;
  final int vehicleId;

  final String stopName;
  final int stopIndex;
  final int sequenceNo;

  final double startLat;
  final double startLon;
  final double endLat;
  final double endLon;

  final double? plannedDistanceKm;
  final double distanceKm;
  final double efficiencyKmPerL;
  final double estimatedFuelL;
  final double? accuracyM;
  final DateTime arrivedAt;

  /// True once the segment row is closed on the server. A false value means the
  /// save is still owed and has to be retried before confirming.
  final bool saved;

  const PendingFuelConfirmation({
    required this.clientSegmentId,
    required this.segmentId,
    required this.tripId,
    required this.destinationId,
    required this.vehicleId,
    required this.stopName,
    required this.stopIndex,
    required this.sequenceNo,
    required this.startLat,
    required this.startLon,
    required this.endLat,
    required this.endLon,
    required this.plannedDistanceKm,
    required this.distanceKm,
    required this.efficiencyKmPerL,
    required this.estimatedFuelL,
    required this.accuracyM,
    required this.arrivedAt,
    required this.saved,
  });

  PendingFuelConfirmation copyWith({
    int? segmentId,
    double? distanceKm,
    double? efficiencyKmPerL,
    double? estimatedFuelL,
    bool? saved,
  }) =>
      PendingFuelConfirmation(
        clientSegmentId: clientSegmentId,
        segmentId: segmentId ?? this.segmentId,
        tripId: tripId,
        destinationId: destinationId,
        vehicleId: vehicleId,
        stopName: stopName,
        stopIndex: stopIndex,
        sequenceNo: sequenceNo,
        startLat: startLat,
        startLon: startLon,
        endLat: endLat,
        endLon: endLon,
        plannedDistanceKm: plannedDistanceKm,
        distanceKm: distanceKm ?? this.distanceKm,
        efficiencyKmPerL: efficiencyKmPerL ?? this.efficiencyKmPerL,
        estimatedFuelL: estimatedFuelL ?? this.estimatedFuelL,
        accuracyM: accuracyM,
        arrivedAt: arrivedAt,
        saved: saved ?? this.saved,
      );

  /// Adopts the numbers the server computed from the stored track. These are
  /// authoritative: the client distance is only a fallback.
  PendingFuelConfirmation mergeServer(Map<String, dynamic> row) => copyWith(
        segmentId: (row['segment_id'] as num?)?.toInt(),
        distanceKm: (row['gps_distance_km'] as num?)?.toDouble(),
        efficiencyKmPerL: (row['vehicle_efficiency'] as num?)?.toDouble(),
        estimatedFuelL: (row['estimated_fuel_l'] as num?)?.toDouble(),
        saved: row['status'] == 'completed',
      );

  Map<String, dynamic> toJson() => {
        'client_segment_id': clientSegmentId,
        'segment_id': segmentId,
        'trip_id': tripId,
        'destination_id': destinationId,
        'vehicle_id': vehicleId,
        'stop_name': stopName,
        'stop_index': stopIndex,
        'sequence_no': sequenceNo,
        'start_lat': startLat,
        'start_lon': startLon,
        'end_lat': endLat,
        'end_lon': endLon,
        'planned_distance_km': plannedDistanceKm,
        'distance_km': distanceKm,
        'efficiency_km_per_l': efficiencyKmPerL,
        'estimated_fuel_l': estimatedFuelL,
        'accuracy_m': accuracyM,
        'arrived_at': arrivedAt.toIso8601String(),
        'saved': saved,
      };

  factory PendingFuelConfirmation.fromJson(Map<String, dynamic> json) =>
      PendingFuelConfirmation(
        clientSegmentId: json['client_segment_id'] as String,
        segmentId: (json['segment_id'] as num?)?.toInt(),
        tripId: (json['trip_id'] as num?)?.toInt(),
        destinationId: (json['destination_id'] as num?)?.toInt(),
        vehicleId: (json['vehicle_id'] as num).toInt(),
        stopName: json['stop_name'] as String,
        stopIndex: (json['stop_index'] as num).toInt(),
        sequenceNo: (json['sequence_no'] as num).toInt(),
        startLat: (json['start_lat'] as num).toDouble(),
        startLon: (json['start_lon'] as num).toDouble(),
        endLat: (json['end_lat'] as num).toDouble(),
        endLon: (json['end_lon'] as num).toDouble(),
        plannedDistanceKm: (json['planned_distance_km'] as num?)?.toDouble(),
        distanceKm: (json['distance_km'] as num).toDouble(),
        efficiencyKmPerL: (json['efficiency_km_per_l'] as num).toDouble(),
        estimatedFuelL: (json['estimated_fuel_l'] as num).toDouble(),
        accuracyM: (json['accuracy_m'] as num?)?.toDouble(),
        arrivedAt:
            DateTime.tryParse(json['arrived_at'] as String? ?? '') ??
                DateTime.now(),
        saved: (json['saved'] as bool?) ?? false,
      );
}

/// Device storage for the one arrival awaiting confirmation.
class PendingArrivalStore {
  PendingArrivalStore({LocalCache? cache})
      : _cache = cache ?? LocalCache.instance;

  final LocalCache _cache;

  Future<PendingFuelConfirmation?> load() async {
    final rows = await _cache.readList(LocalCacheKeys.pendingArrival);
    if (rows.isEmpty) return null;
    try {
      return PendingFuelConfirmation.fromJson(rows.first);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(PendingFuelConfirmation pending) =>
      _cache.saveList(LocalCacheKeys.pendingArrival, [pending.toJson()]);

  Future<void> clear() =>
      _cache.saveList(LocalCacheKeys.pendingArrival, const []);
}
