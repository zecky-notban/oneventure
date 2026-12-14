import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'package:oneventure/data/models.dart';
import 'package:oneventure/data/poi_categories.dart';

import 'fake_fixtures.dart';

/// An in-memory implementation of the oneVenture FastAPI contract, used by the
/// test suite so the app's real HTTP client, parsing, and store logic are
/// exercised without a network.
///
/// The seed data mirrors `data/seed/*.csv` on the backend: 16 destinations
/// plus two dummy gas stations,
/// 5 vehicles, gasoline/diesel prices, and the two demo accounts.
class FakeOneVentureBackend extends http.BaseClient {
  final Map<int, Map<String, dynamic>> _users = {};
  final Map<int, Map<String, dynamic>> _destinations = {};
  final Map<int, Map<int, int>> _ratings = {}; // userId -> {destId: stars}
  final Map<int, Map<String, dynamic>> _vehicles = {};
  final Map<String, Map<String, dynamic>> _fuelPrices = {};
  final Map<String, Map<String, dynamic>> _trips = {};
  final Map<String, int> _tokens = {}; // token -> user id

  int _userId = 1;
  int _destinationId = 1;
  int _vehicleId = 1;
  int _tripId = 1;
  int _menuItemId = 1;
  int _placeRateId = 1;
  int _claimId = 1;

  /// Ownership requests waiting for (or past) Admin review.
  final List<Map<String, dynamic>> _placeClaims = [];

  FakeOneVentureBackend() {
    for (final user in const [
      ('Juan Dela Cruz', 'juan@smartour.ph', 'bagnet123', 'Traveler'),
      ('oneVenture Admin', 'admin@smartour.ph', 'admin123', 'Admin'),
    ]) {
      _users[_userId] = {
        'user_id': _userId,
        'name': user.$1,
        'email': user.$2,
        'password': user.$3,
        'role': user.$4,
      };
      _userId++;
    }
    for (final destination in fakeSeedDestinations) {
      _destinations[_destinationId] = {
        'destination_id': _destinationId,
        'id': 'destination-$_destinationId',
        'name': destination.name,
        'category': destination.category,
        'address': destination.address,
        'latitude': destination.latitude,
        'longitude': destination.longitude,
        'description': destination.description,
        'town': destination.town,
        'rating': destination.rating,
        'rating_count': destination.ratingCount,
        'opening_hours': destination.openingHours,
        'closed_days': destination.closedDays,
        'fuel_price_php': destination.fuelPricePhp,
        'station_prices': <String, dynamic>{},
        'owner_user_id': null,
        'menu': <Map<String, dynamic>>[],
        'rates': <Map<String, dynamic>>[],
        'lgu_status': 'approved',
        'verification_status': 'approved',
      };
      _destinationId++;
    }
    // Mirror the real database: the full EPA-derived catalog from
    // backend/data/processed/vehicles.csv, plus the diesel van (no diesel-van
    // model exists in the source data).
    for (final vehicle in _catalogVehicles()) {
      _vehicles[_vehicleId] = {
        'vehicle_id': _vehicleId,
        'vehicle_type': _slug(_vehicleSeedRow(vehicle)),
        'fuel_type': vehicle.fuelType.name,
        'rated_efficiency': vehicle.ratedKmPerLitre,
        'vehicle_name': vehicle.type,
      };
      _vehicleId++;
    }
    _vehicles[_vehicleId] = {
      'vehicle_id': _vehicleId,
      'vehicle_type': 'van',
      'fuel_type': 'diesel',
      'rated_efficiency': 8.00,
      'vehicle_name': 'Van',
    };
    _vehicleId++;
    _fuelPrices['gasoline'] = {
      'fuel_type': 'gasoline',
      'price_per_liter': 62.50,
      'updated_at': '2026-11-09T08:00:00.000',
    };
    _fuelPrices['diesel'] = {
      'fuel_type': 'diesel',
      'price_per_liter': 58.20,
      'updated_at': '2026-11-09T08:00:00.000',
    };
  }

  Map<String, dynamic> _vehicleSeedRow(Vehicle vehicle) => {
        'vehicle_id': -1,
        'vehicle_type': vehicle.id,
        'vehicle_name': vehicle.type,
      };

  String _slug(Map<String, dynamic> vehicle) {
    final type = (vehicle['vehicle_name'] as String? ?? '').toLowerCase();
    if (type.contains('motor')) return 'motorcycle';
    if (type.contains('suv')) return 'suv';
    if (type.contains('van')) return 'van';
    return 'sedan';
  }

  /// Reads the processed vehicle catalog produced by the backend ETL, so the
  /// fake serves exactly what the real database was seeded with. Falls back to
  /// the small fixture list when the file is not present.
  List<Vehicle> _catalogVehicles() {
    const relativePath = '../backend/data/processed/vehicles.csv';
    final file = File(relativePath);
    if (!file.existsSync()) return fakeSeedVehicles;
    final vehicles = <Vehicle>[];
    for (final line in file
        .readAsLinesSync()
        .skip(1)
        .where((line) => line.trim().isNotEmpty)) {
      final cells = _splitCsvLine(line);
      if (cells.length < 4) continue;
      vehicles.add(Vehicle(
        id: 'catalog-${cells[0]}',
        type: cells[0],
        fuelType: FuelType.values.firstWhere(
          (f) => f.name == cells[1],
          orElse: () => FuelType.gasoline,
        ),
        ratedKmPerLitre: double.tryParse(cells[3]) ?? 10,
      ));
    }
    return vehicles;
  }

  List<String> _splitCsvLine(String line) {
    final cells = <String>[];
    var current = StringBuffer();
    var inQuotes = false;
    for (final char in line.split('')) {
      if (char == '"') {
        inQuotes = !inQuotes;
      } else if (char == ',' && !inQuotes) {
        cells.add(current.toString());
        current = StringBuffer();
      } else {
        current.write(char);
      }
    }
    cells.add(current.toString());
    return cells;
  }

  // --- HTTP plumbing -----------------------------------------------------------

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final Map<String, dynamic> body;
    if (request is http.Request && request.body.isNotEmpty) {
      body = jsonDecode(request.body) as Map<String, dynamic>;
    } else if (request is http.MultipartRequest) {
      body = {
        ...request.fields,
        'file_count': request.files.length,
      };
    } else {
      body = <String, dynamic>{};
    }
    final response = _route(request.method, request.url.path, body, request);
    final encoded = response.body == null ? '' : jsonEncode(response.body);
    return http.StreamedResponse(
      Stream.value(utf8.encode(encoded)),
      response.status,
      headers: {'content-type': 'application/json'},
    );
  }

  ({int status, dynamic body}) _route(
    String method,
    String path,
    Map<String, dynamic> body,
    http.BaseRequest request,
  ) {
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    final token = request.headers['Authorization']?.replaceFirst('Bearer ', '');

    switch (path) {
      case '/health':
        return (status: 200, body: {'status': 'ok'});
      case '/auth/login' when method == 'POST':
        final email = (body['email'] as String? ?? '').toLowerCase();
        for (final user in _users.values) {
          if ((user['email'] as String).toLowerCase() == email &&
              user['password'] == body['password']) {
            final token = 'token-${user['user_id']}';
            _tokens[token] = user['user_id'] as int;
            return (status: 200, body: {
              'access_token': token,
              'token_type': 'bearer',
              'user': _publicUser(user),
            });
          }
        }
        return (status: 401, body: {'detail': 'Invalid email or password.'});
      case '/auth/signup/code' when method == 'POST':
        final email = (body['email'] as String? ?? '').toLowerCase();
        if (_users.values.any(
          (user) => (user['email'] as String).toLowerCase() == email,
        )) {
          return (
            status: 409,
            body: {'detail': 'An account with that email already exists.'},
          );
        }
        return (
          status: 200,
          body: {'ok': true, 'message': 'Verification code sent.'},
        );
      case '/auth/password/forgot' when method == 'POST':
        return (
          status: 200,
          body: {
            'ok': true,
            'message': 'If that email has an account, a reset code was sent.',
          },
        );
      case '/auth/password/reset' when method == 'POST':
        final email = (body['email'] as String? ?? '').toLowerCase();
        final code = (body['code'] as String? ?? '').trim();
        if (code != '123456') {
          return (
            status: 422,
            body: {'detail': 'The code is wrong or has expired.'},
          );
        }
        Map<String, dynamic>? target;
        for (final user in _users.values) {
          if ((user['email'] as String).toLowerCase() == email) target = user;
        }
        if (target == null) {
          return (status: 404, body: {'detail': 'Account not found.'});
        }
        target['password'] = body['new_password'];
        return (
          status: 200,
          body: {'ok': true, 'message': 'Password changed.'},
        );
      case '/auth/signup' when method == 'POST':
        final email = (body['email'] as String? ?? '').toLowerCase();
        final code = body['code'] as String?;
        if (code != null && code != '123456') {
          return (
            status: 422,
            body: {'detail': 'The code is wrong or has expired.'},
          );
        }
        for (final user in _users.values) {
          if ((user['email'] as String).toLowerCase() == email) {
            return (
              status: 409,
              body: {'detail': 'An account with that email already exists.'},
            );
          }
        }
        if (body['account_type'] == 'lgu_admin') {
          return (
            status: 403,
            body: {
              'detail': 'LGU Admin accounts are made by the oneVenture Admin.',
            },
          );
        }
        final role = switch (body['account_type']) {
          'place_owner' => 'Place Owner',
          _ => 'Traveler',
        };
        final user = {
          'user_id': _userId,
          'name': body['name'],
          'email': email,
          'password': body['password'],
          'role': role,
          'municipality': null,
        };
        _users[_userId] = user;
        final userId = _userId;
        _userId++;
        final token = 'token-$userId';
        _tokens[token] = userId;
        return (status: 201, body: {
          'access_token': token,
          'token_type': 'bearer',
          'user': _publicUser(user),
        });
      case '/auth/email/code' when method == 'POST':
        final user = _userForToken(token);
        if (user == null) return (status: 401, body: {'detail': 'Not signed in.'});
        final email = (body['email'] as String? ?? '').toLowerCase();
        if (email == (user['email'] as String).toLowerCase()) {
          return (
            status: 422,
            body: {'detail': 'This is already your email address.'},
          );
        }
        for (final other in _users.values) {
          if ((other['email'] as String).toLowerCase() == email) {
            return (
              status: 409,
              body: {'detail': 'An account with that email already exists.'},
            );
          }
        }
        return (
          status: 200,
          body: {'ok': true, 'message': 'Verification code sent.'},
        );
      case '/auth/me' when method == 'GET':
        final user = _userForToken(token);
        if (user == null) return (status: 401, body: {'detail': 'Not signed in.'});
        return (status: 200, body: _publicUser(user));
      case '/auth/me' when method == 'PUT':
        final user = _userForToken(token);
        if (user == null) return (status: 401, body: {'detail': 'Not signed in.'});
        final email = (body['email'] as String? ?? '').toLowerCase();
        final emailChanged =
            email != (user['email'] as String).toLowerCase();
        if (emailChanged && (body['code'] as String? ?? '') != '123456') {
          return (
            status: 422,
            body: {
              'detail': 'Enter the verification code sent to your new email.',
            },
          );
        }
        for (final other in _users.values) {
          if ((other['email'] as String).toLowerCase() == email &&
              other['user_id'] != user['user_id']) {
            return (
              status: 409,
              body: {'detail': 'An account with that email already exists.'},
            );
          }
        }
        user['name'] = body['name'];
        user['email'] = email;
        return (status: 200, body: _publicUser(user));
      case '/auth/password' when method == 'PUT':
        final user = _userForToken(token);
        if (user == null) return (status: 401, body: {'detail': 'Not signed in.'});
        if (user['password'] != body['current_password']) {
          return (status: 400, body: {'detail': 'Current password is incorrect.'});
        }
        user['password'] = body['new_password'];
        return (status: 200, body: {'ok': true});
    }

    if (segments.isNotEmpty && segments.first == 'places') {
      if (segments.length == 1 && method == 'GET') {
        return (
          status: 200,
          body: _destinations.values.where(_isApproved).toList(),
        );
      }
      return _placeRoutes(method, segments, body, token, request);
    }

    if (segments.isNotEmpty && segments.first == 'destinations') {
      return _destinationRoutes(method, segments, body, token);
    }
    if (segments.isNotEmpty && segments.first == 'stations') {
      return _stationRoutes(method, segments, body, token);
    }
    if (segments.isNotEmpty && segments.first == 'osm') {
      return _discoveryRoutes(method, segments, request);
    }
    if (segments.length == 2 &&
        segments.first == 'admin' &&
        segments[1] == 'lgu-admins' &&
        method == 'POST') {
      final admin = _userForToken(token);
      if (admin == null) return (status: 401, body: {'detail': 'Not signed in.'});
      if (admin['role'] != 'Admin') {
        return (status: 403, body: {'detail': 'Admin account required.'});
      }
      final email = (body['email'] as String? ?? '').trim().toLowerCase();
      for (final user in _users.values) {
        if ((user['email'] as String).toLowerCase() == email) {
          return (
            status: 409,
            body: {'detail': 'An account with that email already exists.'},
          );
        }
      }
      final created = {
        'user_id': _userId,
        'name': (body['name'] as String? ?? '').trim(),
        'email': email,
        'password': 'TempPass123',
        'role': 'LGU Admin',
        'municipality': (body['municipality'] as String? ?? '').trim(),
      };
      _users[_userId] = created;
      _userId++;
      return (status: 201, body: {
        'user': _publicUser(created),
        'temporary_password': 'TempPass123',
        'email_sent': true,
      });
    }
    if (segments.length == 2 &&
        segments.first == 'admin' &&
        segments[1] == 'overview') {
      final user = _userForToken(token);
      if (user == null) return (status: 401, body: {'detail': 'Not signed in.'});
      if (user['role'] != 'Admin') {
        return (status: 403, body: {'detail': 'Admin account required.'});
      }
      var approved = 0;
      var pending = 0;
      var rejected = 0;
      for (final d in _destinations.values) {
        switch (d['verification_status'] as String? ?? 'approved') {
          case 'approved':
            approved++;
          case 'rejected':
            rejected++;
          default:
            pending++;
        }
      }
      final travelers =
          _users.values.where((u) => u['role'] == 'Traveler').length;
      final admins = _users.values.where((u) => u['role'] == 'Admin').length;
      final lguAdmins =
          _users.values.where((u) => u['role'] == 'LGU Admin').length;
      final placeOwners =
          _users.values.where((u) => u['role'] == 'Place Owner').length;
      final pendingClaims = _placeClaims
          .where((claim) =>
              claim['status'] == 'pending' &&
              (claim['lgu_status'] ?? 'pending') == 'approved')
          .length;
      final pendingClaimsLgu = _placeClaims
          .where((claim) => (claim['lgu_status'] ?? 'pending') == 'pending')
          .length;
      final pendingLgu = _destinations.values
          .where((d) => (d['lgu_status'] ?? 'approved') == 'pending')
          .length;
      final pendingFinal = _destinations.values
          .where((d) =>
              (d['lgu_status'] ?? 'approved') == 'approved' &&
              (d['verification_status'] ?? 'approved') == 'pending')
          .length;
      return (status: 200, body: {
        'places': {
          'approved': approved,
          'pending': pending,
          'rejected': rejected,
          'total': approved + pending + rejected,
        },
        'users': {
          'travelers': travelers,
          'admins': admins,
          'lgu_admins': lguAdmins,
          'place_owners': placeOwners,
          'total': travelers + admins + lguAdmins + placeOwners,
        },
        'vehicles': _vehicles.length,
        'fuel_types': _fuelPrices.length,
        'claims': {'pending': pendingClaims, 'pending_lgu': pendingClaimsLgu},
        'reviews': {
          'pending_lgu': pendingLgu,
          'pending_final': pendingFinal,
        },
      });
    }
    if (segments.length >= 2 && segments.first == 'lgu') {
      return _lguRoutes(method, segments, body, token, request);
    }
    if (segments.length >= 2 &&
        segments.first == 'admin' &&
        segments[1] == 'submissions') {
      return _adminSubmissionRoutes(method, segments, body, token);
    }
    if (segments.isNotEmpty && segments.first == 'vehicles') {
      return _vehicleRoutes(method, segments, body);
    }
    if (segments.isNotEmpty && segments.first == 'fuel-prices') {
      return _fuelRoutes(method, segments, body);
    }
    if (segments.isNotEmpty && segments.first == 'trips') {
      return _tripRoutes(method, segments, body, token);
    }
    if (segments.isNotEmpty && segments.first == 'trip-records') {
      return (status: 200, body: <Map<String, dynamic>>[]);
    }
    return (status: 404, body: {'detail': 'Not found: $method $path'});
  }

  Map<String, dynamic>? _userForToken(String? token) {
    final userId = _tokens[token ?? ''];
    return userId == null ? null : _users[userId];
  }

  Map<String, dynamic> _publicUser(Map<String, dynamic> user) => {
        'user_id': user['user_id'],
        'name': user['name'],
        'email': user['email'],
        'role': user['role'],
        'municipality': user['municipality'],
      };

  bool _isApproved(Map<String, dynamic> row) =>
      (row['verification_status'] ?? 'approved') == 'approved';

  // --- Destinations -----------------------------------------------------------

  ({int status, dynamic body}) _destinationRoutes(
    String method,
    List<String> segments,
    Map<String, dynamic> body,
    String? token,
  ) {
    final user = _userForToken(token);
    final userId = user?['user_id'] as int?;

    // POST/DELETE /destinations/{id}/rating
    if (segments.length == 3 && segments[2] == 'rating') {
      final id = int.tryParse(segments[1]);
      if (id == null || !_destinations.containsKey(id)) {
        return (status: 404, body: {'detail': 'Destination not found.'});
      }
      if (userId == null) {
        return (status: 401, body: {'detail': 'Not signed in.'});
      }
      if (method == 'POST') {
        final stars = (body['stars'] as num).toInt().clamp(1, 5);
        _ratings.putIfAbsent(userId, () => {});
        _ratings[userId]![id] = stars;
        final all = _ratings.values
            .map((m) => m[id])
            .whereType<int>()
            .toList();
        _destinations[id]!['rating'] =
            all.isEmpty ? null : all.reduce((a, b) => a + b) / all.length;
        _destinations[id]!['rating_count'] = all.length;
        final dest = Map<String, dynamic>.from(_destinations[id]!);
        dest['my_rating'] = stars;
        return (status: 200, body: dest);
      }
      if (method == 'DELETE') {
        _ratings[userId]?.remove(id);
        final all = _ratings.values
            .map((m) => m[id])
            .whereType<int>()
            .toList();
        _destinations[id]!['rating'] =
            all.isEmpty ? null : all.reduce((a, b) => a + b) / all.length;
        _destinations[id]!['rating_count'] = all.length;
        return (status: 204, body: null);
      }
      return (status: 405, body: {'detail': 'Method not allowed'});
    }

    if (segments.length == 1) {
      if (method == 'GET') {
        final list = _destinations.values.where(_isApproved).map((d) {
          final copy = Map<String, dynamic>.from(d);
          if (userId != null) {
            final mine = _ratings[userId]?[copy['destination_id'] as int];
            if (mine != null) copy['my_rating'] = mine;
          }
          return copy;
        }).toList();
        return (status: 200, body: list);
      }
      if (method == 'POST') {
        final id = _destinationId;
        _destinationId++;
        _destinations[id] = {...body, 'destination_id': id, 'id': 'destination-$id'};
        return (status: 201, body: _destinations[id]);
      }
    }
    final id = int.tryParse(segments[1]);
    if (id == null || !_destinations.containsKey(id)) {
      return (status: 404, body: {'detail': 'Destination not found.'});
    }
    if (method == 'GET') {
      final copy = Map<String, dynamic>.from(_destinations[id]!);
      if (userId != null) {
        final mine = _ratings[userId]?[id];
        if (mine != null) copy['my_rating'] = mine;
      }
      return (status: 200, body: copy);
    }
    if (method == 'PUT') {
      _destinations[id] = {...body, 'destination_id': id, 'id': 'destination-$id'};
      return (status: 200, body: _destinations[id]);
    }
    if (method == 'DELETE') {
      _destinations.remove(id);
      return (status: 204, body: null);
    }
    return (status: 405, body: {'detail': 'Method not allowed'});
  }

  // --- Station Owner self-service -----------------------------------------------

  ({int status, dynamic body}) _stationRoutes(
    String method,
    List<String> segments,
    Map<String, dynamic> body,
    String? token,
  ) {
    final user = _userForToken(token);
    if (user == null) {
      return (status: 401, body: {'detail': 'Not signed in.'});
    }
    final role = user['role'];
    if (role != 'LGU Admin' && role != 'Admin') {
      return (status: 403, body: {'detail': 'LGU Admin account required.'});
    }

    if (segments.length == 2 && segments[1] == 'mine' && method == 'GET') {
      return (
        status: 200,
        body: [
          for (final row in _destinations.values)
            if (row['category'] == 'Gas Station' &&
                row['owner_user_id'] == user['user_id'])
              row,
        ],
      );
    }

    if (segments.length == 1 && method == 'POST') {
      final id = _destinationId++;
      _destinations[id] = {
        ...body,
        'destination_id': id,
        'id': 'destination-$id',
        'category': 'Gas Station',
        'verification_status': role == 'Admin' ? 'approved' : 'pending',
        'lgu_status': 'approved',
        'owner_user_id': user['user_id'],
        'fuel_price_php': null,
        'station_prices': <String, dynamic>{},
      };
      return (status: 201, body: _destinations[id]);
    }

    final id = segments.length >= 2 ? int.tryParse(segments[1]) : null;
    final station = id == null ? null : _destinations[id];
    if (station == null || station['category'] != 'Gas Station') {
      return (status: 404, body: {'detail': 'Station not found.'});
    }
    if (role != 'Admin' && station['owner_user_id'] != user['user_id']) {
      return (
        status: 403,
        body: {'detail': 'You can only manage stations you own.'},
      );
    }

    if (segments.length == 3 && segments[2] == 'prices' && method == 'PUT') {
      final prices = <String, dynamic>{};
      for (final item in (body['prices'] as List? ?? const [])) {
        prices[item['fuel_type'] as String] =
            (item['price_per_liter'] as num).toDouble();
      }
      station['station_prices'] = prices;
      station['fuel_price_php'] = prices['gasoline'] ??
          (prices.isEmpty ? null : prices.values.first);
      return (status: 200, body: station);
    }

    if (segments.length == 2 && method == 'GET') {
      return (status: 200, body: station);
    }
    if (segments.length == 2 && method == 'PUT') {
      station.addAll(body);
      return (status: 200, body: station);
    }
    if (segments.length == 2 && method == 'DELETE') {
      _destinations.remove(id);
      return (status: 204, body: null);
    }
    return (status: 405, body: {'detail': 'Method not allowed'});
  }

  // --- Place Owner self-service ------------------------------------------------

  Map<String, dynamic> _claimJson(Map<String, dynamic> claim) {
    final destination = _destinations[claim['destination_id']];
    final requester = _users[claim['requester_user_id']];
    return {
      ...claim,
      'place_name': destination?['name'] ?? '',
      'category': destination?['category'] ?? '',
      'town': destination?['town'] ?? '',
      'owner_user_id': destination?['owner_user_id'],
      'requester_name': requester?['name'],
      'requester_email': requester?['email'],
    };
  }

  bool _ownsPlace(Map<String, dynamic> place, Map<String, dynamic> user) =>
      user['role'] == 'Admin' || place['owner_user_id'] == user['user_id'];

  ({int status, dynamic body}) _placeRoutes(
    String method,
    List<String> segments,
    Map<String, dynamic> body,
    String? token,
    http.BaseRequest request,
  ) {
    final user = _userForToken(token);
    if (user == null) {
      return (status: 401, body: {'detail': 'Not signed in.'});
    }
    final role = user['role'];
    final isClaimPath = segments.length >= 2 && segments[1] == 'claims';
    if (role == 'LGU Admin' && !isClaimPath) {
      return (
        status: 403,
        body: {'detail': 'LGU Admin accounts can only review claims here.'},
      );
    }
    if (role != 'Place Owner' && role != 'Admin' && role != 'LGU Admin') {
      return (status: 403, body: {'detail': 'Place Owner account required.'});
    }
    final userId = user['user_id'] as int;

    // A place a Place Owner can manage: not a gas station.
    Map<String, dynamic>? ownedPlace(int? id) {
      final place = id == null ? null : _destinations[id];
      if (place == null || place['category'] == PoiCategories.gasStation) {
        return null;
      }
      return _ownsPlace(place, user) ? place : null;
    }

    if (segments.length == 2 && segments[1] == 'mine' && method == 'GET') {
      return (
        status: 200,
        body: [
          for (final row in _destinations.values)
            if (row['category'] != PoiCategories.gasStation &&
                row['owner_user_id'] == userId)
              row,
        ],
      );
    }

    if (segments.length == 2 &&
        segments[1] == 'claimable' &&
        method == 'GET') {
      final search =
          (request.url.queryParameters['search'] ?? '').trim().toLowerCase();
      return (
        status: 200,
        body: [
          for (final row in _destinations.values)
            if ((row['verification_status'] ?? 'approved') == 'approved' &&
                row['owner_user_id'] == null &&
                row['category'] != PoiCategories.gasStation)
              if (search.isEmpty ||
                  (row['name'] as String? ?? '')
                      .toLowerCase()
                      .contains(search) ||
                  (row['town'] as String? ?? '')
                      .toLowerCase()
                      .contains(search) ||
                  (row['category'] as String? ?? '')
                      .toLowerCase()
                      .contains(search))
                row,
        ],
      );
    }

    if (segments.length == 2 && segments[1] == 'claims' && method == 'GET') {
      final municipality = (user['municipality'] as String? ?? '').trim();
      final rows = <Map<String, dynamic>>[];
      for (final claim in _placeClaims) {
        if (role == 'LGU Admin') {
          final town = (_destinations[claim['destination_id']]?['town']
                  as String? ??
              '');
          if (town.toLowerCase() != municipality.toLowerCase()) continue;
        } else if ((claim['lgu_status'] ?? 'pending') != 'approved') {
          // The super admin only sees claims the LGU has accepted.
          continue;
        }
        rows.add(_claimJson(claim));
      }
      rows.sort((a, b) {
        final aPending = role == 'LGU Admin'
            ? (a['lgu_status'] ?? 'pending') == 'pending'
            : a['status'] == 'pending';
        final bPending = role == 'LGU Admin'
            ? (b['lgu_status'] ?? 'pending') == 'pending'
            : b['status'] == 'pending';
        return (aPending ? 0 : 1).compareTo(bPending ? 0 : 1);
      });
      return (status: 200, body: rows);
    }

    if (segments.length == 3 &&
        segments[1] == 'claims' &&
        segments[2] == 'mine' &&
        method == 'GET') {
      return (
        status: 200,
        body: [
          for (final claim in _placeClaims)
            if (claim['requester_user_id'] == userId) _claimJson(claim),
        ],
      );
    }

    if (segments.length == 3 &&
        segments[1] == 'claims' &&
        method == 'GET') {
      final requestId = int.tryParse(segments[2]);
      Map<String, dynamic>? claim;
      for (final row in _placeClaims) {
        if (row['request_id'] == requestId) {
          claim = row;
          break;
        }
      }
      if (claim == null) {
        return (status: 404, body: {'detail': 'Claim not found.'});
      }
      return (status: 200, body: _claimJson(claim));
    }

    if (segments.length == 3 &&
        segments[1] == 'claims' &&
        method == 'PUT') {
      final requestId = int.tryParse(segments[2]);
      Map<String, dynamic>? claim;
      for (final row in _placeClaims) {
        if (row['request_id'] == requestId) {
          claim = row;
          break;
        }
      }
      if (claim == null) {
        return (status: 404, body: {'detail': 'Claim not found.'});
      }
      final status = body['status'] as String? ?? 'rejected';

      if (role == 'LGU Admin') {
        final town = (_destinations[claim['destination_id']]?['town']
                as String? ??
            '');
        final municipality = (user['municipality'] as String? ?? '').trim();
        if (town.toLowerCase() != municipality.toLowerCase()) {
          return (
            status: 403,
            body: {'detail': 'This claim is not in your review area.'},
          );
        }
        if ((claim['lgu_status'] ?? 'pending') != 'pending') {
          return (
            status: 409,
            body: {
              'detail': 'This claim has already been reviewed by the LGU.',
            },
          );
        }
        claim['lgu_reviewed_at'] = '2026-12-01T09:30:00.000';
        claim['lgu_reviewed_by_user_id'] = userId;
        claim['lgu_remarks'] = body['remarks'];
        if (status == 'approved') {
          claim['lgu_status'] = 'approved';
        } else {
          claim['lgu_status'] = 'rejected';
          claim['status'] = 'rejected';
          claim['reviewed_at'] = '2026-12-01T09:30:00.000';
          claim['reviewed_by_user_id'] = userId;
          claim['review_remarks'] = body['remarks'];
        }
        return (status: 200, body: _claimJson(claim));
      }

      if (role != 'Admin') {
        return (status: 403, body: {'detail': 'Admin account required.'});
      }
      if ((claim['lgu_status'] ?? 'pending') != 'approved') {
        return (
          status: 409,
          body: {'detail': 'The LGU Admin must accept this claim first.'},
        );
      }
      if (claim['status'] != 'pending') {
        return (
          status: 409,
          body: {'detail': 'This claim has already been reviewed.'},
        );
      }
      if (status == 'approved') {
        final destination = _destinations[claim['destination_id']];
        if (destination == null || destination['owner_user_id'] != null) {
          return (
            status: 409,
            body: {'detail': 'That place already has an owner.'},
          );
        }
        destination['owner_user_id'] = claim['requester_user_id'];
      }
      claim['status'] = status;
      claim['reviewed_at'] = '2026-12-01T10:00:00.000';
      claim['reviewed_by_user_id'] = userId;
      claim['review_remarks'] = body['remarks'];
      return (status: 200, body: _claimJson(claim));
    }

    if (segments.length == 1 && method == 'POST') {
      final id = _destinationId++;
      _destinations[id] = {
        ...body,
        'destination_id': id,
        'id': 'destination-$id',
        'verification_status': 'pending',
        'lgu_status': 'pending',
        'owner_user_id': userId,
        'fuel_price_php': null,
        'station_prices': <String, dynamic>{},
        'menu': <Map<String, dynamic>>[],
        'rates': <Map<String, dynamic>>[],
      };
      return (status: 201, body: _destinations[id]);
    }

    final id = segments.length >= 2 ? int.tryParse(segments[1]) : null;
    final place = id == null ? null : _destinations[id];
    if (place == null || place['category'] == PoiCategories.gasStation) {
      return (status: 404, body: {'detail': 'Place not found.'});
    }

    if (segments.length == 3 &&
        segments[2] == 'claim' &&
        method == 'POST') {
      if ((place['verification_status'] ?? 'approved') != 'approved') {
        return (status: 404, body: {'detail': 'Place not found.'});
      }
      if (place['owner_user_id'] != null) {
        return (
          status: 409,
          body: {'detail': 'That place already has an owner.'},
        );
      }
      final existing = _placeClaims.where((claim) =>
          claim['destination_id'] == id &&
          claim['requester_user_id'] == userId &&
          claim['status'] == 'pending');
      if (existing.isNotEmpty) {
        return (
          status: 409,
          body: {'detail': 'You already have a pending claim.'},
        );
      }
      final claim = <String, dynamic>{
        'request_id': _claimId++,
        'destination_id': id,
        'requester_user_id': userId,
        'status': 'pending',
        'lgu_status': 'pending',
        'message': body['message'],
        'created_at': '2026-12-01T09:00:00.000',
        'reviewed_at': null,
        'reviewed_by_user_id': null,
        'review_remarks': null,
        'lgu_reviewed_at': null,
        'lgu_reviewed_by_user_id': null,
        'lgu_remarks': null,
      };
      _placeClaims.add(claim);
      return (status: 201, body: _claimJson(claim));
    }

    if (ownedPlace(id) == null) {
      return (
        status: 403,
        body: {'detail': 'You can only manage places you own.'},
      );
    }

    if (segments.length == 3 &&
        segments[2] == 'menu' &&
        method == 'PUT') {
      if (!PoiCategories.isFood(place['category'] as String)) {
        return (
          status: 422,
          body: {'detail': 'Only restaurants and cafes publish a menu.'},
        );
      }
      final items = <Map<String, dynamic>>[];
      for (final item in (body['items'] as List? ?? const [])) {
        items.add({
          'menu_item_id': _menuItemId++,
          'name': item['name'],
          'description': item['description'],
          'price_php': (item['price_php'] as num).toDouble(),
          'category': item['category'],
          'sort_order': item['sort_order'] ?? 0,
        });
      }
      place['menu'] = items;
      if (items.isNotEmpty) {
        final total = items.fold<double>(
          0,
          (sum, item) => sum + (item['price_php'] as num).toDouble(),
        );
        place['avg_meal_cost_php'] = total / items.length;
      }
      return (status: 200, body: place);
    }

    if (segments.length == 3 &&
        segments[2] == 'rates' &&
        method == 'PUT') {
      if (!PoiCategories.isLodging(place['category'] as String)) {
        return (
          status: 422,
          body: {'detail': 'Only transient and accommodation places publish rates.'},
        );
      }
      final rates = <Map<String, dynamic>>[];
      for (final rate in (body['rates'] as List? ?? const [])) {
        rates.add({
          'place_rate_id': _placeRateId++,
          'label': rate['label'],
          'capacity': rate['capacity'],
          'price_per_night_php':
              (rate['price_per_night_php'] as num).toDouble(),
          'price_per_person_php': rate['price_per_person_php'] == null
              ? null
              : (rate['price_per_person_php'] as num).toDouble(),
          'description': rate['description'],
          'sort_order': rate['sort_order'] ?? 0,
        });
      }
      place['rates'] = rates;
      if (rates.isNotEmpty) {
        place['lodging_cost_per_night_php'] = rates
            .map((rate) => rate['price_per_night_php'] as double)
            .reduce((a, b) => a < b ? a : b);
      }
      return (status: 200, body: place);
    }

    if (segments.length == 2 && method == 'GET') {
      return (status: 200, body: place);
    }
    if (segments.length == 2 && method == 'PUT') {
      place.addAll(body);
      // Match the backend: changing category retires details that no longer fit.
      if (!PoiCategories.isFood(place['category'] as String)) {
        place['menu'] = <Map<String, dynamic>>[];
      }
      if (!PoiCategories.isLodging(place['category'] as String)) {
        place['rates'] = <Map<String, dynamic>>[];
      }
      return (status: 200, body: place);
    }
    if (segments.length == 2 && method == 'DELETE') {
      _destinations.remove(id);
      return (status: 204, body: null);
    }
    return (status: 405, body: {'detail': 'Method not allowed'});
  }

  // --- Two-stage submissions ----------------------------------------------------

  ({int status, dynamic body}) _lguRoutes(
    String method,
    List<String> segments,
    Map<String, dynamic> body,
    String? token,
    http.BaseRequest request,
  ) {
    final user = _userForToken(token);
    if (user == null || user['role'] != 'LGU Admin') {
      return (status: 403, body: {'detail': 'LGU Admin account required.'});
    }
    final municipality = (user['municipality'] as String? ?? '').trim();
    if (municipality.isEmpty) {
      return (
        status: 403,
        body: {'detail': 'No municipality is assigned to your LGU account.'},
      );
    }
    if (segments.length == 2 && segments[1] == 'submissions' && method == 'GET') {
      final status = request.url.queryParameters['status'] ?? 'pending';
      final rows = _destinations.values.where((row) {
        if ((row['town'] as String? ?? '').toLowerCase() !=
            municipality.toLowerCase()) {
          return false;
        }
        if (status != 'all' &&
            (row['lgu_status'] ?? 'approved') != status) {
          return false;
        }
        return true;
      }).toList();
      return (
        status: 200,
        body: {'items': rows, 'total': rows.length, 'municipality': municipality},
      );
    }
    if (segments.length == 3 &&
        segments[1] == 'submissions' &&
        method == 'PUT') {
      final id = int.tryParse(segments[2]);
      final row = id == null ? null : _destinations[id];
      if (row == null) {
        return (status: 404, body: {'detail': 'Submission not found.'});
      }
      if ((row['town'] as String? ?? '').toLowerCase() !=
          municipality.toLowerCase()) {
        return (
          status: 403,
          body: {'detail': 'This place is not in your municipality.'},
        );
      }
      if ((row['lgu_status'] ?? 'approved') != 'pending') {
        return (
          status: 409,
          body: {'detail': 'This submission has already been reviewed by the LGU.'},
        );
      }
      final decision = body['status'] as String? ?? 'rejected';
      row['lgu_status'] = decision;
      if (decision == 'rejected') row['verification_status'] = 'rejected';
      return (status: 200, body: row);
    }
    return (status: 404, body: {'detail': 'Not found: $method /lgu'});
  }

  ({int status, dynamic body}) _adminSubmissionRoutes(
    String method,
    List<String> segments,
    Map<String, dynamic> body,
    String? token,
  ) {
    final user = _userForToken(token);
    if (user == null || user['role'] != 'Admin') {
      return (status: 403, body: {'detail': 'Admin account required.'});
    }
    if (segments.length == 2 && method == 'GET') {
      final rows = _destinations.values.where((row) {
        if ((row['lgu_status'] ?? 'approved') != 'approved') return false;
        return (row['verification_status'] ?? 'approved') == 'pending';
      }).toList();
      return (
        status: 200,
        body: {'items': rows, 'total': rows.length},
      );
    }
    if (segments.length == 3 && method == 'PUT') {
      final id = int.tryParse(segments[2]);
      final row = id == null ? null : _destinations[id];
      if (row == null) {
        return (status: 404, body: {'detail': 'Submission not found.'});
      }
      if ((row['lgu_status'] ?? 'approved') != 'approved') {
        return (
          status: 409,
          body: {'detail': 'The LGU Admin must accept this place first.'},
        );
      }
      if ((row['verification_status'] ?? 'approved') != 'pending') {
        return (
          status: 409,
          body: {'detail': 'This submission has already been reviewed.'},
        );
      }
      row['verification_status'] = body['status'] as String? ?? 'rejected';
      return (status: 200, body: row);
    }
    return (status: 404, body: {'detail': 'Not found: $method /admin/submissions'});
  }

  // --- Map discovery ---------------------------------------------------------

  ({int status, dynamic body}) _discoveryRoutes(
    String method,
    List<String> segments,
    http.BaseRequest request,
  ) {
    if (segments.length == 2 && segments[1] == 'pois' && method == 'GET') {
      final q = request.url.queryParameters;
      final search = (q['search'] ?? '').trim().toLowerCase();
      final category = q['category'];
      final approved = _destinations.values.where((d) {
        if ((d['verification_status'] ?? 'approved') != 'approved') return false;
        if (category != null && category.isNotEmpty && d['category'] != category) {
          return false;
        }
        if (search.isNotEmpty) {
          final name = (d['name'] as String? ?? '').toLowerCase();
          final town = (d['town'] as String? ?? '').toLowerCase();
          if (!name.contains(search) && !town.contains(search)) return false;
        }
        return true;
      }).toList();
      final limit = int.tryParse(q['limit'] ?? '300') ?? 300;
      final offset = int.tryParse(q['offset'] ?? '0') ?? 0;
      final page = approved.skip(offset).take(limit).toList();
      final next = offset + page.length;
      return (status: 200, body: {
        'items': page,
        'total': approved.length,
        'has_more': next < approved.length,
        'next_offset': next < approved.length ? next : null,
      });
    }
    return (status: 404, body: {'detail': 'Not found: $method /osm'});
  }

  // --- Vehicles ----------------------------------------------------------------

  ({int status, dynamic body}) _vehicleRoutes(
    String method,
    List<String> segments,
    Map<String, dynamic> body,
  ) {
    if (segments.length == 1) {
      if (method == 'GET') return (status: 200, body: _vehicles.values.toList());
      if (method == 'POST') {
        for (final vehicle in _vehicles.values) {
          if ((vehicle['vehicle_name'] as String? ?? '').toLowerCase() ==
                  (body['vehicle_name'] as String? ?? '').toLowerCase() &&
              vehicle['fuel_type'] == body['fuel_type']) {
            return (
              status: 409,
              body: {'detail': 'A vehicle with that name and fuel already exists.'},
            );
          }
        }
        final id = _vehicleId;
        _vehicleId++;
        _vehicles[id] = {...body, 'vehicle_id': id};
        return (status: 201, body: _vehicles[id]);
      }
    }
    final id = int.tryParse(segments[1]);
    if (id == null || !_vehicles.containsKey(id)) {
      return (status: 404, body: {'detail': 'Vehicle not found.'});
    }
    if (method == 'GET') return (status: 200, body: _vehicles[id]);
    if (method == 'PUT') {
      _vehicles[id] = {...body, 'vehicle_id': id};
      return (status: 200, body: _vehicles[id]);
    }
    if (method == 'DELETE') {
      _vehicles.remove(id);
      return (status: 204, body: null);
    }
    return (status: 405, body: {'detail': 'Method not allowed'});
  }

  // --- Fuel prices ---------------------------------------------------------------

  ({int status, dynamic body}) _fuelRoutes(
    String method,
    List<String> segments,
    Map<String, dynamic> body,
  ) {
    if (segments.length == 1 && method == 'GET') {
      return (status: 200, body: _fuelPrices.values.toList());
    }
    final fuelType = segments[1];
    if (!_fuelPrices.containsKey(fuelType)) {
      return (status: 404, body: {'detail': 'Unknown fuel type.'});
    }
    if (method == 'PUT') {
      _fuelPrices[fuelType] = {
        'fuel_type': fuelType,
        'price_per_liter': body['price_per_liter'],
        'updated_at': '2026-11-28T00:00:00.000',
      };
      return (status: 200, body: _fuelPrices[fuelType]);
    }
    return (status: 405, body: {'detail': 'Method not allowed'});
  }

  // --- Trips ---------------------------------------------------------------------

  ({int status, dynamic body}) _tripRoutes(
    String method,
    List<String> segments,
    Map<String, dynamic> body,
    String? token,
  ) {
    final user = _userForToken(token);
    if (segments.length == 1 && method == 'GET') {
      return (
        status: 200,
        body: [
          for (final trip in _trips.values)
            if (trip['user_id'] == user?['user_id']) trip,
        ],
      );
    }
    if (segments.length == 1 && method == 'POST') {
      final vehicle = _vehicles[(body['vehicle_id'] as num).toInt()];
      if (vehicle == null) return (status: 404, body: {'detail': 'Vehicle not found.'});
      final fuelType = vehicle['fuel_type'] as String;
      final price = (_fuelPrices[fuelType]?['price_per_liter'] as num).toDouble();
      final efficiency = (vehicle['rated_efficiency'] as num).toDouble();
      final destinationIds = [
        for (final id in body['destination_ids'] as List) (id as num).toInt()
      ];
      var distance = 0.0;
      for (var i = 1; i < destinationIds.length; i++) {
        final a = _destinations[destinationIds[i - 1]]!;
        final b = _destinations[destinationIds[i]]!;
        distance += _haversine(
          (a['latitude'] as num).toDouble(),
          (a['longitude'] as num).toDouble(),
          (b['latitude'] as num).toDouble(),
          (b['longitude'] as num).toDouble(),
        );
      }
      final litres = distance / efficiency;
      final tripId = (body['client_trip_id'] as String?) ?? '${_tripId++}';
      _tripId++;
      final trip = {
        'trip_id': tripId,
        'user_id': user?['user_id'],
        'vehicle_id': vehicle['vehicle_id'],
        'fuel_price_id': 1,
        'name': body['name'] ?? 'Trip',
        'status': body['status'] ?? 'planned',
        'total_distance_km': distance,
        'travel_time_min': (distance / 40 * 60).round(),
        'predicted_fuel_l': litres,
        'trip_expense': litres * price,
        'created_at': '2026-11-28T00:00:00.000',
        'fuel_type': fuelType,
        'fuel_price_per_litre': price,
        'rated_efficiency_snapshot': efficiency,
        if (body['start_lat'] != null) ...{
          'start_lat': body['start_lat'],
          'start_lon': body['start_lon'],
          if (body['start_name'] != null) 'start_name': body['start_name'],
        },
        'stops': [
          for (var i = 0; i < destinationIds.length; i++)
            {'destination_id': destinationIds[i], 'stop_order': i + 1},
        ],
      };
      _trips[tripId] = trip;
      return (status: 201, body: trip);
    }
    final tripId = segments.length > 1 ? segments[1] : '';
    final trip = _trips[tripId];
    if (trip == null || trip['user_id'] != user?['user_id']) {
      return (status: 404, body: {'detail': 'Trip not found.'});
    }
    if (method == 'GET') return (status: 200, body: trip);
    if (method == 'PUT') {
      if (body.containsKey('status')) trip['status'] = body['status'];
      if (body.containsKey('name')) trip['name'] = body['name'];
      if (body['start_lat'] != null) {
        trip['start_lat'] = body['start_lat'];
        trip['start_lon'] = body['start_lon'];
        if (body['start_name'] != null) trip['start_name'] = body['start_name'];
      }
      if (body.containsKey('destination_ids')) {
        final destinationIds = [
          for (final id in body['destination_ids'] as List) (id as num).toInt()
        ];
        var distance = 0.0;
        for (var i = 1; i < destinationIds.length; i++) {
          final a = _destinations[destinationIds[i - 1]]!;
          final b = _destinations[destinationIds[i]]!;
          distance += _haversine(
            (a['latitude'] as num).toDouble(),
            (a['longitude'] as num).toDouble(),
            (b['latitude'] as num).toDouble(),
            (b['longitude'] as num).toDouble(),
          );
        }
        final vehicle = _vehicles[trip['vehicle_id']]!;
        final efficiency = (vehicle['rated_efficiency'] as num).toDouble();
        final fuelType = vehicle['fuel_type'] as String;
        final price = (_fuelPrices[fuelType]?['price_per_liter'] as num).toDouble();
        final litres = distance / efficiency;
        trip['destination_ids'] = destinationIds;
        trip['total_distance_km'] = distance;
        trip['travel_time_min'] = (distance / 40 * 60).round();
        trip['predicted_fuel_l'] = litres;
        trip['trip_expense'] = litres * price;
        trip['stops'] = [
          for (var i = 0; i < destinationIds.length; i++)
            {'destination_id': destinationIds[i], 'stop_order': i + 1},
        ];
      }
      return (status: 200, body: trip);
    }
    if (method == 'DELETE') {
      _trips.remove(tripId);
      return (status: 204, body: null);
    }
    return (status: 405, body: {'detail': 'Method not allowed'});
  }

  double _haversine(double lat1, double lon1, double lat2, double lon2) {
    const radius = 6371.0088;
    double rad(double d) => d * 3.141592653589793 / 180;
    final lat1r = rad(lat1);
    final lat2r = rad(lat2);
    final dLat = rad(lat2 - lat1);
    final dLon = rad(lon2 - lon1);
    final h = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1r) * cos(lat2r) * sin(dLon / 2) * sin(dLon / 2);
    return 2 * radius * asin(min(1.0, sqrt(h)));
  }
}
