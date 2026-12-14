import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/map/oneventure_map.dart';
import 'api_config.dart';

/// Typed HTTP client for the curated map places.
///
/// `GET /places` supplies editorial labels for the map. It is an enhancement,
/// not data: the destinations the app renders come from the backend through
/// `ApiClient`, and a device that cannot reach the backend still gets a working
/// map of the district — just without the curated labels on it.
class OneVentureApi {
  static const Duration timeout = Duration(seconds: 12);

  /// Base URL used by the app. See [ApiConfig] for the override switch.
  static String get defaultBaseUrl => ApiConfig.baseUrl;

  /// Shared client, so every screen uses one connection pool.
  static OneVentureApi? _instance;

  static OneVentureApi get instance =>
      _instance ??= OneVentureApi(baseUrl: defaultBaseUrl);

  /// Test seam: swap in a client backed by a mock transport.
  @visibleForTesting
  static set debugInstance(OneVentureApi? api) => _instance = api;

  final String baseUrl;
  final http.Client _client;

  OneVentureApi({required this.baseUrl, http.Client? client})
      : _client = client ?? http.Client();

  /// GET /places — the team's curated map places.
  ///
  /// These are the labels drawn on the map, and they are editorial: the team
  /// decides which places appear, what each is called on the map, and the zoom
  /// window it appears in.
  ///
  /// Returns an empty list rather than throwing when the backend is down. A map
  /// with no curated labels is still a perfectly good map of the district, so
  /// an offline device should degrade to bare cartography rather than an error.
  Future<List<MapPlace>> places() async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/places'))
          .timeout(timeout);
      // Deliberately no throw on a non-200. Curated labels are an enhancement
      // over the base map, not the map itself, so every failure path here ends
      // in an empty list and a district that still renders.
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(res.body) as List<dynamic>;
      return [
        for (final e in list) MapPlace.fromJson(e as Map<String, dynamic>),
      ];
    } on TimeoutException {
      return const [];
    } on http.ClientException {
      return const [];
    } on FormatException {
      // A 200 with a body that is not the shape we expect means a proxy, a
      // captive portal or a mismatched backend. Same reasoning: show the map
      // without curated labels rather than failing the screen.
      return const [];
    } on TypeError {
      // jsonDecode gave us a map or a scalar where a list was expected.
      return const [];
    }
  }
}
