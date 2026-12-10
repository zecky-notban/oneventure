import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-local storage: the signed-in session (token + user) and the
/// tracking write-ahead queue. Nothing else is cached — the app is fully
/// online, so reference data and trips always come from the backend.
///
/// When the platform channel is unavailable (widget tests), every read/write
/// transparently falls back to an in-memory map so the rest of the app neither
/// knows nor cares.
class LocalCache {
  LocalCache._();

  static final LocalCache instance = LocalCache._();

  final Map<String, String> _memory = {};
  SharedPreferences? _prefs;

  Future<SharedPreferences?> _preferences() async {
    if (_prefs != null) return _prefs;
    try {
      _prefs = await SharedPreferences.getInstance();
    } on Exception {
      // Platform channel unavailable (tests / exotic embedders): memory only.
      _prefs = null;
    }
    return _prefs;
  }

  Future<String?> _read(String key) async {
    final prefs = await _preferences();
    return prefs?.getString(key) ?? _memory[key];
  }

  Future<void> _write(String key, String value) async {
    _memory[key] = value;
    final prefs = await _preferences();
    await prefs?.setString(key, value);
  }

  Future<void> _remove(String key) async {
    _memory.remove(key);
    final prefs = await _preferences();
    await prefs?.remove(key);
  }

  // --- Session ---------------------------------------------------------------

  /// Reads the bearer token persisted by [saveToken].
  Future<String?> readToken() => _read(LocalCacheKeys.token);

  Future<Map<String, dynamic>?> readUser() async {
    final raw = await _read(LocalCacheKeys.user);
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } on FormatException {
      return null;
    }
  }

  Future<void> saveToken(String token) => _write(LocalCacheKeys.token, token);

  Future<void> saveUser(Map<String, dynamic> user) =>
      _write(LocalCacheKeys.user, jsonEncode(user));

  Future<void> clearSession() async {
    await _remove(LocalCacheKeys.token);
    await _remove(LocalCacheKeys.user);
  }

  // --- JSON blobs -------------------------------------------------------------

  Future<List<Map<String, dynamic>>> readList(String key) async {
    final raw = await _read(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [
        for (final item in jsonDecode(raw) as List<dynamic>)
          item as Map<String, dynamic>
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> saveList(String key, List<Map<String, dynamic>> items) =>
      _write(key, jsonEncode(items));
}

/// Storage keys. The app is fully online, so the only persisted state is the
/// signed-in session and the tracking write-ahead queue, which protects a
/// completed segment from being lost if the app closes mid-save.
abstract final class LocalCacheKeys {
  static const String token = 'auth.token';
  static const String user = 'auth.user';
  static const String pendingArrival = 'track.pending_arrival';
}
