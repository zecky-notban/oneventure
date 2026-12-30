import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'app_store.dart';
import 'auth_service.dart';
import 'models.dart';

/// Station list comes from the backend; every successful write re-syncs [AppStore].
class StationStore extends ChangeNotifier {
  StationStore._() {
    _accountEmail = AuthService.instance.current?.email;
    AuthService.instance.addListener(_onAuthChanged);
  }

  static final StationStore instance = StationStore._();

  List<Destination> _stations = const [];
  bool _loading = false;
  String? _error;
  String? _accountEmail;

  /// A different account must never inherit the previous owner's list.
  void _onAuthChanged() {
    final email = AuthService.instance.current?.email;
    if (email == _accountEmail) return;
    _accountEmail = email;
    _stations = const [];
    _loading = false;
    _error = null;
    notifyListeners();
  }

  List<Destination> get stations => List.unmodifiable(_stations);
  bool get loading => _loading;
  String? get error => _error;

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final rows = await ApiClient.instance.getMyStations();
      _stations = [
        for (final row in rows)
          AppStore.destinationFromServer(row as Map<String, dynamic>),
      ];
    } on ApiException catch (error) {
      _error = error.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> ensureLoaded() async {
    if (_stations.isEmpty && !_loading) await load();
  }

  Future<Destination> create(Map<String, dynamic> body) async {
    final row = await ApiClient.instance.createStation(body);
    return _absorb(row);
  }

  Future<Destination> update(int stationId, Map<String, dynamic> body) async {
    final row = await ApiClient.instance.updateStation(stationId, body);
    return _absorb(row);
  }

  /// [prices] is keyed by [StationFuelTypes] slug; callers omit blank fields.
  Future<Destination> setPrices(
    int stationId,
    Map<String, double> prices,
  ) async {
    final row = await ApiClient.instance.setStationPrices(stationId, [
      for (final entry in prices.entries)
        {'fuel_type': entry.key, 'price_per_liter': entry.value},
    ]);
    return _absorb(row);
  }

  Future<Destination> uploadImage(
    int stationId,
    UploadFileData file, {
    String? caption,
  }) async {
    final row = await ApiClient.instance.uploadStationImage(
      stationId,
      file,
      caption: caption,
    );
    final image = ListingImage.fromJson(row);
    final index = _stations.indexWhere(
      (station) => station.serverId == stationId,
    );
    if (index < 0) {
      throw ApiException('Reload the station list and try again.');
    }
    final station = _stations[index];
    final next = [..._stations];
    next[index] = station.copyWith(images: [...station.images, image]);
    _stations = next;
    notifyListeners();
    return next[index];
  }

  Future<void> deleteImage(int stationId, int imageId) async {
    await ApiClient.instance.deleteStationImage(stationId, imageId);
    final index = _stations.indexWhere(
      (station) => station.serverId == stationId,
    );
    if (index < 0) return;
    final station = _stations[index];
    final next = [..._stations];
    next[index] = station.copyWith(
      images: [
        for (final image in station.images)
          if (image.imageId != imageId) image,
      ],
    );
    _stations = next;
    notifyListeners();
  }

  Future<void> delete(int stationId) async {
    await ApiClient.instance.deleteStation(stationId);
    _stations = [
      for (final station in _stations)
        if (station.serverId != stationId) station,
    ];
    notifyListeners();
    unawaited(AppStore.instance.syncWithServer());
  }

  Destination _absorb(Map<String, dynamic> row) {
    final station = AppStore.destinationFromServer(row);
    final index = _stations.indexWhere(
      (existing) => existing.serverId == station.serverId,
    );
    if (index == -1) {
      _stations = [..._stations, station];
    } else {
      final next = [..._stations];
      next[index] = station;
      _stations = next;
    }
    notifyListeners();
    unawaited(AppStore.instance.syncWithServer());
    return station;
  }
}
