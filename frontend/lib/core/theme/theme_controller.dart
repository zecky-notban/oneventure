import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Central theme-mode control for oneVenture.
///
/// Holds the user's [ThemeMode] choice — system default, light, or dark —
/// notifies the app the moment it changes, and persists the manual choice so
/// it survives restarts. The system default follows the OS live: Flutter
/// rebuilds [MaterialApp] with the platform's brightness whenever the OS
/// switches, so nothing here has to observe the platform beyond the initial
/// [ThemeMode.system].
class ThemeController extends ChangeNotifier {
  ThemeController._();

  static final ThemeController instance = ThemeController._();

  static const _prefKey = 'oneventure.theme_mode';

  ThemeMode _mode = ThemeMode.system;
  bool _restored = false;

  /// The active mode. [ThemeMode.system] until the user picks an override.
  ThemeMode get mode => _mode;

  /// True once [restore] has completed. Guards against a user toggle racing
  /// the (very fast) preference read at startup.
  bool get restored => _restored;

  /// Loads the persisted choice. Safe to call more than once; the app calls it
  /// once during startup, before the first frame.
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
      // A broken preference store must never keep the app from launching;
      // system mode is a perfectly good fallback.
      _mode = ThemeMode.system;
    }
    _restored = true;
    notifyListeners();
  }

  /// Switches the theme mode, applies it immediately, and persists it.
  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, mode.name);
    } catch (_) {
      // The in-memory choice still applies for this session even if the
      // preference write fails.
    }
  }

  /// Resets the in-memory mode without persisting; used by tests so the
  /// singleton does not leak a mode between cases.
  @visibleForTesting
  void setModeForTest(ThemeMode mode) {
    _mode = mode;
    notifyListeners();
  }
}
