import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'app_store.dart';
import 'auth_service.dart';
import 'models.dart';

/// In-memory state for the Place Owner shell.
///
/// The owner sees only the places on their own account (``GET /places/mine``),
/// the approved unowned places they can ask to manage, and their own claim
/// requests. Writes go straight to the backend; a successful write re-syncs
/// [AppStore] so the traveler catalogue sees the change immediately.
class PlaceStore extends ChangeNotifier {
  PlaceStore._() {
    _accountEmail = AuthService.instance.current?.email;
    AuthService.instance.addListener(_onAuthChanged);
  }

  static final PlaceStore instance = PlaceStore._();

  List<Destination> _places = const [];
  List<Destination> _claimable = const [];
  List<PlaceClaim> _claims = const [];
  bool _loading = false;
  bool _claimsLoading = false;
  String? _error;
  String? _accountEmail;

  void _onAuthChanged() {
    final email = AuthService.instance.current?.email;
    if (email == _accountEmail) return;
    _accountEmail = email;
    _places = const [];
    _claimable = const [];
    _claims = const [];
    _loading = false;
    _claimsLoading = false;
    _error = null;
    notifyListeners();
  }

  List<Destination> get places => List.unmodifiable(_places);
  List<Destination> get claimable => List.unmodifiable(_claimable);
  List<PlaceClaim> get claims => List.unmodifiable(_claims);
  bool get loading => _loading;
  bool get claimsLoading => _claimsLoading;
  String? get error => _error;

  /// The owner's pending or approved request for [destinationId], if any.
  PlaceClaim? claimFor(int destinationId) {
    for (final claim in _claims) {
      if (claim.destinationId == destinationId && !claim.isRejected) {
        return claim;
      }
    }
    return null;
  }

  @visibleForTesting
  void resetForTest() {
    _places = const [];
    _claimable = const [];
    _claims = const [];
    _loading = false;
    _claimsLoading = false;
    _error = null;
  }

  Future<void> loadMine() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final rows = await ApiClient.instance.getMyPlaces();
      _places = [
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
    if (_places.isEmpty && !_loading) await loadMine();
  }

  Future<void> loadClaimable({String? search}) async {
    try {
      final rows = await ApiClient.instance.getClaimablePlaces(search: search);
      _claimable = [
        for (final row in rows)
          AppStore.destinationFromServer(row as Map<String, dynamic>),
      ];
      notifyListeners();
    } on ApiException catch (error) {
      _error = error.message;
      notifyListeners();
    }
  }

  Future<void> loadClaims() async {
    _claimsLoading = true;
    notifyListeners();
    try {
      final rows = await ApiClient.instance.getMyPlaceClaims();
      _claims = [
        for (final row in rows)
          PlaceClaim.fromJson(row as Map<String, dynamic>),
      ];
    } on ApiException catch (error) {
      _error = error.message;
    } finally {
      _claimsLoading = false;
      notifyListeners();
    }
  }

  Future<Destination> create(Map<String, dynamic> body) async {
    final row = await ApiClient.instance.createPlace(body);
    return _absorb(row);
  }

  Future<Destination> update(int placeId, Map<String, dynamic> body) async {
    final row = await ApiClient.instance.updatePlace(placeId, body);
    return _absorb(row);
  }

  Future<Destination> setMenu(
    int placeId,
    List<MenuItem> items,
  ) async {
    final row = await ApiClient.instance.setPlaceMenu(placeId, [
      for (final item in items) item.toJson(),
    ]);
    return _absorb(row);
  }

  Future<Destination> setRates(
    int placeId,
    List<PlaceRate> rates,
  ) async {
    final row = await ApiClient.instance.setPlaceRates(placeId, [
      for (final rate in rates) rate.toJson(),
    ]);
    return _absorb(row);
  }

  Future<List<SupportingDocument>> documents(int placeId) async {
    final rows = await ApiClient.instance.getPlaceDocuments(placeId);
    return [
      for (final row in rows)
        SupportingDocument.fromJson(row as Map<String, dynamic>),
    ];
  }

  Future<SupportingDocument> uploadDocument(
    int placeId,
    UploadFileData file,
    String documentType,
  ) async {
    final row = await ApiClient.instance.uploadPlaceDocument(
      placeId,
      file,
      documentType: documentType,
    );
    return SupportingDocument.fromJson(row);
  }

  Future<void> deleteDocument(int placeId, int documentId) =>
      ApiClient.instance.deletePlaceDocument(placeId, documentId);

  /// Uploads one public image and adds it to the local copy of the place.
  Future<Destination> uploadImage(
    int placeId,
    UploadFileData file, {
    String? caption,
  }) async {
    final row = await ApiClient.instance.uploadPlaceImage(
      placeId,
      file,
      caption: caption,
    );
    final image = ListingImage.fromJson(row);
    final index = _places.indexWhere((place) => place.serverId == placeId);
    if (index >= 0) {
      final place = _places[index];
      final next = [..._places];
      next[index] = place.copyWith(images: [...place.images, image]);
      _places = next;
      notifyListeners();
      return next[index];
    }
    return Destination(
      id: 'destination-$placeId',
      serverId: placeId,
      name: '',
      category: '',
      town: '',
      latitude: 0,
      longitude: 0,
      images: [image],
    );
  }

  Future<void> deleteImage(int placeId, int imageId) async {
    await ApiClient.instance.deletePlaceImage(placeId, imageId);
    final index = _places.indexWhere((place) => place.serverId == placeId);
    if (index < 0) return;
    final place = _places[index];
    final next = [..._places];
    next[index] = place.copyWith(
      images: [
        for (final image in place.images)
          if (image.imageId != imageId) image,
      ],
    );
    _places = next;
    notifyListeners();
  }

  /// Sends a draft to the LGU queue. The backend refuses it when no supporting
  /// document is attached, so the form shows that error inline.
  Future<Destination> submit(int placeId) async {
    final row = await ApiClient.instance.submitPlace(placeId);
    return _absorb(row);
  }

  Future<void> delete(int placeId) async {
    await ApiClient.instance.deletePlace(placeId);
    _places = [
      for (final place in _places)
        if (place.serverId != placeId) place,
    ];
    notifyListeners();
    unawaited(AppStore.instance.syncWithServer());
  }

  Future<PlaceClaim> requestClaim(
    int placeId, {
    String? message,
    List<UploadFileData> documents = const [],
    List<String> documentTypes = const [],
  }) async {
    final row = await ApiClient.instance.requestPlaceClaim(
      placeId,
      message: message,
      documents: documents,
      documentTypes: documentTypes,
    );
    final claim = PlaceClaim.fromJson(row);
    _claims = [claim, ..._claims];
    _claimable = [
      for (final place in _claimable)
        if (place.serverId != placeId) place,
    ];
    notifyListeners();
    return claim;
  }

  Destination _absorb(Map<String, dynamic> row) {
    final place = AppStore.destinationFromServer(row);
    final index = _places.indexWhere(
      (existing) => existing.serverId == place.serverId,
    );
    if (index == -1) {
      _places = [..._places, place];
    } else {
      final next = [..._places];
      next[index] = place;
      _places = next;
    }
    notifyListeners();
    unawaited(AppStore.instance.syncWithServer());
    return place;
  }
}
