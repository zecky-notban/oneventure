import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';

/// Thrown by [ApiClient] when a backend call fails.
///
/// [isNetworkError] distinguishes "the server is unreachable" (the app should
/// keep its local data and retry later) from a real rejection such as a wrong
/// password or a duplicate email (the app should show [message]).
class ApiException implements Exception {
  final String message;
  final bool isNetworkError;

  ApiException(this.message, {this.isNetworkError = false});

  @override
  String toString() => message;
}

/// One file picked by the owner, ready to upload. Keeping bytes here means the
/// data layer does not depend on a platform file picker.
class UploadFileData {
  final String name;
  final List<int> bytes;

  const UploadFileData({required this.name, required this.bytes});
}

/// Typed HTTP client for the SmarTour FastAPI backend.
///
/// Every backend endpoint the app uses has a method here. The bearer token is
/// held in memory — [AuthService] loads it from [LocalCache] at startup and
/// updates it on login/logout — so a session survives an app restart.
class ApiClient {
  /// Base URL used by the app. See [ApiConfig] for the override switch.
  static String get defaultBaseUrl => ApiConfig.baseUrl;

  static const Duration timeout = Duration(seconds: 6);

  static ApiClient? _instance;

  static ApiClient get instance => _instance ??= ApiClient._();

  /// Test seam: swap in a client backed by a mock transport.
  @visibleForTesting
  static set debugInstance(ApiClient? api) => _instance = api;

  final String baseUrl;
  final http.Client _client;
  String? _token;

  ApiClient._() : baseUrl = defaultBaseUrl, _client = http.Client();

  @visibleForTesting
  ApiClient.forTest({required http.Client httpClient})
      : baseUrl = defaultBaseUrl,
        _client = httpClient;

  /// Test seam: a client whose every request fails immediately with a network
  /// error — the offline path without waiting on sockets.
  @visibleForTesting
  static ApiClient offlineForTest() =>
      ApiClient.forTest(httpClient: _OfflineClient());

  /// Sets (or clears) the bearer token used for authenticated calls.
  void setToken(String? token) => _token = (token?.isEmpty ?? true) ? null : token;

  Map<String, String> _headers({bool auth = true}) => {
        'Content-Type': 'application/json',
        if (auth && _token != null) 'Authorization': 'Bearer $_token',
      };

  /// Headers for an authenticated image request. Public approved images load
  /// without them; this lets an owner preview a pending listing's image.
  Map<String, String> get authHeaders => {
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  /// Media URLs come back as backend paths such as `/media/images/4`.
  static String resolveMediaUrl(String? url) {
    if (url == null || url.isEmpty) return '';
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return '${ApiClient.defaultBaseUrl}$url';
  }

  Future<dynamic> _sendMultipart(
    String method,
    String path, {
    Map<String, String> fields = const {},
    List<({String field, UploadFileData file})> files = const [],
    bool auth = true,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    try {
      final request = http.MultipartRequest(method, uri);
      if (auth && _token != null) {
        request.headers['Authorization'] = 'Bearer $_token';
      }
      request.fields.addAll(fields);
      for (final entry in files) {
        request.files.add(
          http.MultipartFile.fromBytes(
            entry.field,
            entry.file.bytes,
            filename: entry.file.name,
          ),
        );
      }
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 60));
      final decoded = response.body.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return decoded;
      }
      final detail = decoded is Map<String, dynamic> ? decoded['detail'] : null;
      throw ApiException(
        detail is String ? detail : 'Upload failed (${response.statusCode}).',
      );
    } on TimeoutException {
      throw ApiException(
        'The upload did not finish. Check your connection and try again.',
        isNetworkError: true,
      );
    } on http.ClientException {
      throw ApiException(
        'Cannot reach the SmarTour server. Check your connection.',
        isNetworkError: true,
      );
    } on FormatException {
      throw ApiException(
        'The SmarTour server sent an unexpected response.',
        isNetworkError: true,
      );
    }
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    bool auth = true,
    Duration? timeout,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final effectiveTimeout = timeout ?? ApiClient.timeout;
    try {
      final request = http.Request(method, uri)
        ..headers.addAll(_headers(auth: auth));
      if (body != null) request.body = jsonEncode(body);
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(effectiveTimeout);
      final decoded = response.body.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode >= 200 && response.statusCode < 300) return decoded;
      final detail = decoded is Map<String, dynamic> ? decoded['detail'] : null;
      throw ApiException(
        detail is String ? detail : 'Request failed (${response.statusCode}).',
      );
    } on TimeoutException {
      throw ApiException(
        'The SmarTour server is not responding. Check your connection.',
        isNetworkError: true,
      );
    } on http.ClientException {
      throw ApiException(
        'Cannot reach the SmarTour server. Check your connection.',
        isNetworkError: true,
      );
    } on FormatException {
      throw ApiException(
        'The SmarTour server sent an unexpected response.',
        isNetworkError: true,
      );
    }
  }

  // --- Auth ----------------------------------------------------------------

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async =>
      await _send(
        'POST',
        '/auth/login',
        body: {'email': email, 'password': password},
        auth: false,
      ) as Map<String, dynamic>;

  Future<Map<String, dynamic>> signup({
    required String name,
    required String email,
    required String password,
    String accountType = 'traveler',
    String? municipality,
    String? code,
  }) async =>
      await _send(
        'POST',
        '/auth/signup',
        body: {
          'name': name,
          'email': email,
          'password': password,
          'account_type': accountType,
          'municipality': municipality,
          'code': code,
        },
        auth: false,
      ) as Map<String, dynamic>;

  /// `POST /auth/signup/code` — email a six-digit verification code.
  Future<Map<String, dynamic>> requestSignupCode(String email) async =>
      await _send(
        'POST',
        '/auth/signup/code',
        body: {'email': email},
        auth: false,
      ) as Map<String, dynamic>;

  /// `POST /auth/password/forgot` — email a password-reset code.
  Future<Map<String, dynamic>> requestPasswordReset(String email) async =>
      await _send(
        'POST',
        '/auth/password/forgot',
        body: {'email': email},
        auth: false,
      ) as Map<String, dynamic>;

  /// `POST /auth/password/reset` — check the emailed code and set a new
  /// password.
  Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async =>
      await _send(
        'POST',
        '/auth/password/reset',
        body: {
          'email': email,
          'code': code,
          'new_password': newPassword,
        },
        auth: false,
      ) as Map<String, dynamic>;

  Future<Map<String, dynamic>> me() async =>
      await _send('GET', '/auth/me') as Map<String, dynamic>;

  Future<Map<String, dynamic>> updateProfile({
    required String name,
    required String email,
    String? code,
  }) async =>
      await _send(
        'PUT',
        '/auth/me',
        body: {'name': name, 'email': email, 'code': code},
      ) as Map<String, dynamic>;

  /// `POST /auth/email/code` — send a code to the new email address.
  Future<Map<String, dynamic>> requestEmailChangeCode(String email) async =>
      await _send(
        'POST',
        '/auth/email/code',
        body: {'email': email},
      ) as Map<String, dynamic>;

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) =>
      _send('PUT', '/auth/password', body: {
        'current_password': currentPassword,
        'new_password': newPassword,
      });

  // --- Reference data --------------------------------------------------------

  Future<List<dynamic>> getDestinations() async =>
      await _send('GET', '/destinations', auth: true) as List<dynamic>;

  /// Paginated destination fetch for the Explore browse list.
  ///
  /// Returns a record of `{items, hasMore}`. [search]/[category] are applied
  /// server-side; [offset] continues a previous page.
  Future<({List<dynamic> items, bool hasMore})> getDestinationsPage({
    int limit = 10,
    int offset = 0,
    String? search,
    String? category,
  }) async {
    final params = <String>[
      'limit=$limit',
      'offset=$offset',
      if (search != null && search.trim().isNotEmpty)
        'search=${Uri.encodeQueryComponent(search.trim())}',
      if (category != null && category.isNotEmpty && category != 'All')
        'category=${Uri.encodeQueryComponent(category)}',
    ];
    final path = '/destinations?${params.join('&')}';
    final decoded = await _send('GET', path, auth: true);
    if (decoded is List) {
      // Legacy (non-paginated) response.
      return (items: decoded, hasMore: false);
    }
    final map = decoded as Map<String, dynamic>;
    final items = (map['items'] as List<dynamic>?) ?? const [];
    final hasMore = (map['has_more'] as bool?) ?? false;
    return (items: items, hasMore: hasMore);
  }

  /// Submit (or update) the signed-in traveler's rating for a destination.
  Future<Map<String, dynamic>> rateDestination(int destinationId, int stars) async =>
      await _send('POST', '/destinations/$destinationId/rating',
          body: {'stars': stars}) as Map<String, dynamic>;

  /// Remove the signed-in traveler's rating for a destination.
  Future<void> clearDestinationRating(int destinationId) async =>
      await _send('DELETE', '/destinations/$destinationId/rating');

  Future<Map<String, dynamic>> createDestination(Map<String, dynamic> body) async =>
      await _send('POST', '/destinations', body: body) as Map<String, dynamic>;

  Future<Map<String, dynamic>> updateDestination(
    int serverId,
    Map<String, dynamic> body,
  ) async =>
      await _send('PUT', '/destinations/$serverId', body: body) as Map<String, dynamic>;

  Future<void> deleteDestination(int serverId) =>
      _send('DELETE', '/destinations/$serverId');

  // --- LGU Admin station management ------------------------------------------

  /// `GET /stations/mine` — stations added by the signed-in LGU Admin.
  Future<List<dynamic>> getMyStations() async =>
      await _send('GET', '/stations/mine') as List<dynamic>;

  Future<Map<String, dynamic>> createStation(Map<String, dynamic> body) async =>
      await _send('POST', '/stations', body: body) as Map<String, dynamic>;

  Future<Map<String, dynamic>> updateStation(
    int stationId,
    Map<String, dynamic> body,
  ) async =>
      await _send('PUT', '/stations/$stationId', body: body)
          as Map<String, dynamic>;

  Future<void> deleteStation(int stationId) =>
      _send('DELETE', '/stations/$stationId');

  /// `PUT /stations/{id}/prices` — replaces the station's price list.
  Future<Map<String, dynamic>> setStationPrices(
    int stationId,
    List<Map<String, dynamic>> prices,
  ) async =>
      await _send('PUT', '/stations/$stationId/prices',
          body: {'prices': prices}) as Map<String, dynamic>;

  // --- Place Owner self-service ----------------------------------------------

  /// `GET /places/mine` — places owned by the signed-in Place Owner.
  Future<List<dynamic>> getMyPlaces() async =>
      await _send('GET', '/places/mine') as List<dynamic>;

  Future<Map<String, dynamic>> createPlace(Map<String, dynamic> body) async =>
      await _send('POST', '/places', body: body) as Map<String, dynamic>;

  Future<Map<String, dynamic>> updatePlace(
    int placeId,
    Map<String, dynamic> body,
  ) async =>
      await _send('PUT', '/places/$placeId', body: body)
          as Map<String, dynamic>;

  Future<void> deletePlace(int placeId) =>
      _send('DELETE', '/places/$placeId');

  /// `PUT /places/{id}/menu` — replaces a restaurant/cafe menu.
  Future<Map<String, dynamic>> setPlaceMenu(
    int placeId,
    List<Map<String, dynamic>> items,
  ) async =>
      await _send('PUT', '/places/$placeId/menu',
          body: {'items': items}) as Map<String, dynamic>;

  /// `PUT /places/{id}/rates` — replaces transient/lodging options.
  Future<Map<String, dynamic>> setPlaceRates(
    int placeId,
    List<Map<String, dynamic>> rates,
  ) async =>
      await _send('PUT', '/places/$placeId/rates',
          body: {'rates': rates}) as Map<String, dynamic>;

  /// Approved, still-unowned places a Place Owner can ask to manage.
  Future<List<dynamic>> getClaimablePlaces({String? search}) async {
    final query = (search ?? '').trim();
    final path = query.isEmpty
        ? '/places/claimable'
        : '/places/claimable?search=${Uri.encodeQueryComponent(query)}';
    return await _send('GET', path) as List<dynamic>;
  }

  /// `POST /places/{id}/claim` — multipart, because at least one supporting
  /// document is mandatory before a reviewer sees the request.
  Future<Map<String, dynamic>> requestPlaceClaim(
    int placeId, {
    String? message,
    List<UploadFileData> documents = const [],
    List<String> documentTypes = const [],
  }) async =>
      await _sendMultipart(
        'POST',
        '/places/$placeId/claim',
        fields: {
          'message': message ?? '',
          if (documentTypes.isNotEmpty)
            'document_types_json': jsonEncode(documentTypes),
        },
        files: [
          for (final doc in documents) (field: 'files', file: doc),
        ],
      ) as Map<String, dynamic>;

  /// One claim with its supporting documents (claimant or reviewer).
  Future<Map<String, dynamic>> getPlaceClaim(int requestId) async =>
      await _send('GET', '/places/claims/$requestId') as Map<String, dynamic>;

  Future<List<dynamic>> getMyPlaceClaims() async =>
      await _send('GET', '/places/claims/mine') as List<dynamic>;

  /// Admin review queue.
  Future<List<dynamic>> getPlaceClaims() async =>
      await _send('GET', '/places/claims') as List<dynamic>;

  Future<Map<String, dynamic>> reviewPlaceClaim(
    int requestId,
    String status, {
    String? remarks,
  }) async =>
      await _send('PUT', '/places/claims/$requestId',
          body: {'status': status, 'remarks': remarks})
          as Map<String, dynamic>;

  // --- Listing media ----------------------------------------------------------

  /// `GET /places/{id}/documents` — confidential metadata for the owner or a
  /// reviewer. Never called from a traveler-facing screen.
  Future<List<dynamic>> getPlaceDocuments(int placeId) async =>
      await _send('GET', '/places/$placeId/documents') as List<dynamic>;

  Future<Map<String, dynamic>> uploadPlaceImage(
    int placeId,
    UploadFileData file, {
    String? caption,
  }) async =>
      await _sendMultipart(
        'POST',
        '/places/$placeId/images',
        fields: {'caption': ?caption},
        files: [(field: 'file', file: file)],
      ) as Map<String, dynamic>;

  Future<Map<String, dynamic>> replacePlaceImage(
    int placeId,
    int imageId,
    UploadFileData file,
  ) async =>
      await _sendMultipart(
        'PUT',
        '/places/$placeId/images/$imageId',
        files: [(field: 'file', file: file)],
      ) as Map<String, dynamic>;

  Future<void> deletePlaceImage(int placeId, int imageId) =>
      _send('DELETE', '/places/$placeId/images/$imageId');

  Future<Map<String, dynamic>> uploadPlaceDocument(
    int placeId,
    UploadFileData file, {
    required String documentType,
  }) async =>
      await _sendMultipart(
        'POST',
        '/places/$placeId/documents',
        fields: {'document_type': documentType},
        files: [(field: 'file', file: file)],
      ) as Map<String, dynamic>;

  Future<void> deletePlaceDocument(int placeId, int documentId) =>
      _send('DELETE', '/places/$placeId/documents/$documentId');

  /// `POST /places/{id}/submit` — validates that at least one supporting
  /// document is attached, then sends the draft to the LGU queue.
  Future<Map<String, dynamic>> submitPlace(int placeId) async =>
      await _send('POST', '/places/$placeId/submit') as Map<String, dynamic>;

  Future<Map<String, dynamic>> uploadStationImage(
    int stationId,
    UploadFileData file, {
    String? caption,
  }) async =>
      await _sendMultipart(
        'POST',
        '/stations/$stationId/images',
        fields: {'caption': ?caption},
        files: [(field: 'file', file: file)],
      ) as Map<String, dynamic>;

  Future<void> deleteStationImage(int stationId, int imageId) =>
      _send('DELETE', '/stations/$stationId/images/$imageId');

  // --- Map discovery ---------------------------------------------------------

  /// `GET /osm/pois` — approved places for the visible map area.
  ///
  /// The backend clamps [south]/[west]/[north]/[east] to the First District,
  /// so an over-wide viewport can never pull in province-wide data. Only
  /// Admin-approved rows are returned.
  Future<({List<dynamic> items, int total, bool hasMore, int? nextOffset})>
      discoverPlaces({
    String? search,
    String? category,
    double? south,
    double? west,
    double? north,
    double? east,
    int limit = 300,
    int offset = 0,
  }) async {
    final params = <String>[
      'limit=$limit',
      'offset=$offset',
      if (search != null && search.trim().isNotEmpty)
        'search=${Uri.encodeQueryComponent(search.trim())}',
      if (category != null && category.isNotEmpty)
        'category=${Uri.encodeQueryComponent(category)}',
      if (south != null && west != null && north != null && east != null) ...[
        'south=$south',
        'west=$west',
        'north=$north',
        'east=$east',
      ],
    ];
    final decoded = await _send(
      'GET',
      '/osm/pois?${params.join('&')}',
      auth: false,
    ) as Map<String, dynamic>;
    final items = (decoded['items'] as List<dynamic>?) ?? const [];
    return (
      items: items,
      total: (decoded['total'] as num?)?.toInt() ?? items.length,
      hasMore: (decoded['has_more'] as bool?) ?? false,
      nextOffset: (decoded['next_offset'] as num?)?.toInt(),
    );
  }

  // --- Two-stage place approval ----------------------------------------------

  /// `GET /lgu/submissions` — submissions in the LGU Admin's municipality.
  Future<List<dynamic>> getLguSubmissions({String status = 'pending'}) async {
    final decoded = await _send(
      'GET',
      '/lgu/submissions?status=${Uri.encodeQueryComponent(status)}',
    ) as Map<String, dynamic>;
    return (decoded['items'] as List<dynamic>?) ?? const [];
  }

  /// `PUT /lgu/submissions/{id}` — first review stage.
  Future<Map<String, dynamic>> reviewLguSubmission(
    int destinationId,
    String status, {
    String? remarks,
  }) async =>
      await _send('PUT', '/lgu/submissions/$destinationId',
          body: {'status': status, 'remarks': remarks})
          as Map<String, dynamic>;

  /// `GET /lgu/submissions/{id}` — full detail with documents.
  Future<Map<String, dynamic>> getLguSubmission(int destinationId) async =>
      await _send('GET', '/lgu/submissions/$destinationId')
          as Map<String, dynamic>;

  /// `GET /admin/submissions/{id}` — full detail with documents.
  Future<Map<String, dynamic>> getAdminSubmission(int destinationId) async =>
      await _send('GET', '/admin/submissions/$destinationId')
          as Map<String, dynamic>;

  /// `GET /admin/submissions` — the final review queue (LGU already accepted).
  Future<List<dynamic>> getPendingSubmissions({String status = 'pending'}) async {
    final decoded = await _send(
      'GET',
      '/admin/submissions?status=${Uri.encodeQueryComponent(status)}',
    ) as Map<String, dynamic>;
    return (decoded['items'] as List<dynamic>?) ?? const [];
  }

  /// `PUT /admin/submissions/{id}` — final super-admin approval.
  Future<Map<String, dynamic>> reviewSubmission(
    int destinationId,
    String status, {
    String? remarks,
  }) async =>
      await _send('PUT', '/admin/submissions/$destinationId',
          body: {'status': status, 'remarks': remarks})
          as Map<String, dynamic>;

  // --- Notifications ----------------------------------------------------------

  Future<List<dynamic>> getNotifications({bool unreadOnly = false}) async =>
      await _send(
        'GET',
        '/notifications${unreadOnly ? '?unread_only=true' : ''}',
      ) as List<dynamic>;

  Future<int> getUnreadNotificationCount() async {
    final row = await _send('GET', '/notifications/unread-count')
        as Map<String, dynamic>;
    return (row['unread'] as num?)?.toInt() ?? 0;
  }

  Future<void> markNotificationRead(int notificationId) =>
      _send('PUT', '/notifications/$notificationId/read');

  Future<void> markAllNotificationsRead() =>
      _send('PUT', '/notifications/read-all');

  /// Fetch a confidential document with the signed-in account's token.
  Future<List<int>> downloadDocument(String url) async {
    final uri = Uri.parse(resolveMediaUrl(url));
    final response = await _client.get(uri, headers: authHeaders);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    throw ApiException('You cannot download this document.');
  }

  /// `GET /admin/overview` — aggregated Admin dashboard counts (places by
  /// review state, tourist accounts, vehicles, fuel types) in one round trip.
  Future<Map<String, dynamic>> getAdminOverview() async =>
      await _send('GET', '/admin/overview') as Map<String, dynamic>;

  /// `POST /admin/lgu-admins` — make a municipal LGU Admin account. The reply
  /// has the user, the one-time temporary password, and whether email worked.
  Future<Map<String, dynamic>> createLguAdmin({
    required String name,
    required String email,
    required String municipality,
  }) async =>
      await _send(
        'POST',
        '/admin/lgu-admins',
        body: {
          'name': name,
          'email': email,
          'municipality': municipality,
        },
      ) as Map<String, dynamic>;

  Future<List<dynamic>> getVehicles() async =>
      await _send('GET', '/vehicles', auth: false) as List<dynamic>;

  Future<Map<String, dynamic>> createVehicle(Map<String, dynamic> body) async =>
      await _send('POST', '/vehicles', body: body) as Map<String, dynamic>;

  Future<Map<String, dynamic>> updateVehicle(
    int serverId,
    Map<String, dynamic> body,
  ) async =>
      await _send('PUT', '/vehicles/$serverId', body: body) as Map<String, dynamic>;

  Future<void> deleteVehicle(int serverId) => _send('DELETE', '/vehicles/$serverId');

  Future<List<dynamic>> getFuelPrices() async =>
      await _send('GET', '/fuel-prices', auth: false) as List<dynamic>;

  Future<Map<String, dynamic>> updateFuelPrice(
    String fuelType,
    double pricePerLiter,
  ) async =>
      await _send('PUT', '/fuel-prices/$fuelType',
          body: {'price_per_liter': pricePerLiter}) as Map<String, dynamic>;

  // --- Fuel estimates ----------------------------------------------------------
  // `POST /predict` and `POST /estimate` exist on the backend and are covered
  // by its tests, but the app's estimates flow through `/estimate`-shaped
  // responses in Track and the itinerary recommender, so no typed wrapper is
  // needed here.

  // --- Itinerary recommendation ----------------------------------------------

  /// The recommender ranks, routes, prices, and predicts fuel server-side, so
  /// these calls get a longer budget than the default six seconds.
  static const Duration _itineraryTimeout = Duration(seconds: 45);

  /// `GET /itinerary/defaults` — labelled category cost defaults.
  Future<Map<String, dynamic>> getItineraryDefaults() async =>
      await _send('GET', '/itinerary/defaults', auth: false)
          as Map<String, dynamic>;

  /// `POST /itinerary/candidates` — ranked destinations for the picker.
  Future<Map<String, dynamic>> getItineraryCandidates(
    Map<String, dynamic> body,
  ) async =>
      await _send(
        'POST',
        '/itinerary/candidates',
        body: body,
        timeout: _itineraryTimeout,
      ) as Map<String, dynamic>;

  /// `POST /itinerary/recommend` — the backend's ordered, priced itinerary.
  Future<Map<String, dynamic>> recommendItinerary(
    Map<String, dynamic> body,
  ) async =>
      await _send(
        'POST',
        '/itinerary/recommend',
        body: body,
        timeout: _itineraryTimeout,
      ) as Map<String, dynamic>;

  // --- Trips -----------------------------------------------------------------

  /// Trips are estimate-heavy endpoints: creating or updating one re-runs the
  /// route over the remote database (vehicle, stops, price, insert, reload ≈
  /// a dozen round-trips), so they get a generous timeout instead of
  /// [ApiClient.timeout]'s 6 seconds. A 6s budget made the app give up while
  /// the server was still writing — the trip saved even though the app said
  /// it could not reach SmarTour.
  static const Duration _tripTimeout = Duration(seconds: 60);

  Future<List<dynamic>> getTrips({String? status}) async {
    final query = status == null ? '' : '?status=$status';
    return await _send('GET', '/trips$query', timeout: _tripTimeout)
        as List<dynamic>;
  }

  Future<Map<String, dynamic>> createTrip(Map<String, dynamic> body) async =>
      await _send('POST', '/trips', body: body, timeout: _tripTimeout)
          as Map<String, dynamic>;

  Future<Map<String, dynamic>> updateTrip(
    int tripId,
    Map<String, dynamic> body,
  ) async =>
      await _send('PUT', '/trips/$tripId', body: body, timeout: _tripTimeout)
          as Map<String, dynamic>;

  Future<void> deleteTrip(int tripId) => _send('DELETE', '/trips/$tripId');

  // --- Trip segments ---------------------------------------------------------

  /// `POST /trip-segments` — opens a recorded journey segment.
  Future<Map<String, dynamic>> startTripSegment({
    required String clientSegmentId,
    required int vehicleId,
    required double startLat,
    required double startLon,
    int? tripId,
    int? destinationId,
    int sequenceNo = 1,
    String? startName,
    String? endName,
    double? endLat,
    double? endLon,
    double? plannedDistanceKm,
    List<Map<String, dynamic>> points = const [],
  }) async {
    final body = <String, dynamic>{
      'client_segment_id': clientSegmentId,
      'vehicle_id': vehicleId,
      'sequence_no': sequenceNo,
      'start_lat': startLat,
      'start_lon': startLon,
    };
    if (tripId != null) body['trip_id'] = tripId;
    if (destinationId != null) body['destination_id'] = destinationId;
    if (startName != null) body['start_name'] = startName;
    if (endName != null) body['end_name'] = endName;
    if (endLat != null && endLon != null) {
      body['end_lat'] = endLat;
      body['end_lon'] = endLon;
    }
    if (plannedDistanceKm != null) {
      body['planned_distance_km'] = plannedDistanceKm;
    }
    if (points.isNotEmpty) body['points'] = points;
    return await _send('POST', '/trip-segments', body: body)
        as Map<String, dynamic>;
  }

  Future<void> addTripSegmentPoints(
    int segmentId,
    List<Map<String, dynamic>> points,
  ) =>
      _send('POST', '/trip-segments/$segmentId/points', body: {'points': points});

  /// `POST /trip-segments/{id}/finish` — closes a segment. Idempotent.
  Future<Map<String, dynamic>> finishTripSegment(
    int segmentId, {
    String status = 'completed',
    double? endLat,
    double? endLon,
    double? gpsDistanceKm,
    double? accuracyM,
    List<Map<String, dynamic>> points = const [],
  }) async {
    final body = <String, dynamic>{'status': status};
    if (endLat != null && endLon != null) {
      body['end_lat'] = endLat;
      body['end_lon'] = endLon;
    }
    if (gpsDistanceKm != null) body['gps_distance_km'] = gpsDistanceKm;
    if (accuracyM != null) body['accuracy_m'] = accuracyM;
    if (points.isNotEmpty) body['points'] = points;
    return await _send('POST', '/trip-segments/$segmentId/finish', body: body)
        as Map<String, dynamic>;
  }

  /// `POST /trip-segments/{id}/fuel-confirmation` — rates the formula estimate
  /// as `too_low`, `close` or `too_much`. `close` accepts the estimate; the
  /// other two keep the direction only. Idempotent for the same answer.
  Future<Map<String, dynamic>> confirmSegmentFuel(
    int segmentId, {
    required String feedback,
  }) async {
    return await _send(
      'POST',
      '/trip-segments/$segmentId/fuel-confirmation',
      body: {'feedback': feedback},
    ) as Map<String, dynamic>;
  }

}

class _OfflineClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw http.ClientException('Offline');
  }
}
