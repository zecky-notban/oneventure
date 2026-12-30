import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the user's [ThemeMode] override; system mode follows the OS live.
class ThemeController extends ChangeNotifier {
  ThemeController._();

  static final ThemeController instance = ThemeController._();

  static const _prefKey = 'oneventure.theme_mode';

  ThemeMode _mode = ThemeMode.system;
  bool _restored = false;

  ThemeMode get mode => _mode;

  /// Guards against a user toggle racing the startup preference read.
  bool get restored => _restored;

  Future<void> restore() async {
    if (_restored) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_prefKey);
      if (stored != null) {
        _mode = ThemeMode.values.firstWhere(
          (m) => m.name == stored,
          orElse: () => ThemeMode.system,
        );
      }
    } catch (_) {
      // A broken preference store must never block app launch.
      _mode = ThemeMode.system;
    }
    _restored = true;
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, mode.name);
    } catch (_) {
      // In-memory choice still applies if the preference write fails.
    }
  }
}
