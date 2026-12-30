abstract final class ApiConfig {
  static const String _base = String.fromEnvironment('ONEVENTURE_API_BASE');

  static String get baseUrl {
    if (_base.isEmpty) {
      throw StateError(
        'ONEVENTURE_API_BASE is not set. '
        'Run with --dart-define-from-file=.env',
      );
    }
    return _base;
  }
}