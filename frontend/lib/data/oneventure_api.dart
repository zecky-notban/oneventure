import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/map/oneventure_map.dart';
import 'api_config.dart';

class OneVentureApi {
  static const Duration timeout = Duration(seconds: 12);

  static String get defaultBaseUrl => ApiConfig.baseUrl;

  static OneVentureApi? _instance;

  static OneVentureApi get instance =>
      _instance ??= OneVentureApi(baseUrl: defaultBaseUrl);

  final String baseUrl;
  final http.Client _client;

  OneVentureApi({required this.baseUrl, http.Client? client})
      : _client = client ?? http.Client();

  Future<List<MapPlace>> places() async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/places'))
          .timeout(timeout);
     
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
      return const [];
    } on TypeError {
      return const [];
    }
  }
}
