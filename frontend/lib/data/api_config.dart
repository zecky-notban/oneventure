import 'package:flutter/foundation.dart' show kIsWeb;

/// Single source of truth for the oneVenture backend address.
///
/// The value comes from the build environment rather than from source, so each
/// machine (or CI job) points at its own server without a code edit. Copy
/// `frontend/.env.example` to `frontend/.env` (gitignored) and pass it at build
/// time:
///
/// ```sh
/// flutter run --dart-define-from-file=.env
/// flutter build apk --dart-define-from-file=.env
/// ```
///
/// `--dart-define-from-file` accepts this `.env` format or a JSON file, and the
/// keys become `String.fromEnvironment` constants.
///
/// **This is public configuration, not a secret.** Anything compiled in can be
/// read back out of the app binary, so API keys, passwords, and tokens belong
/// in `backend/.env` on the server. A keyed third-party service is called
/// through the backend, never from here.
///
/// The default below is only a fallback so a checkout without a `.env` still
/// builds; useful values:
/// * Physical phone on the same Wi-Fi: the dev machine's LAN IP (`hostname -I`).
/// * Android emulator: `http://10.0.2.2:8000`.
/// * USB device with `adb reverse tcp:8000 tcp:8000`: `http://127.0.0.1:8000`.
/// * Web: nothing — the address is derived from the page, see [baseUrl].
abstract final class ApiConfig {
  /// The build-time override, empty when `.env` does not set one.
  static const String _override = String.fromEnvironment('ONEVENTURE_API_BASE');

  /// The dev machine, used by a compiled phone app when nothing overrides it.
  /// A built app has no way to discover the server, so it needs a constant.
  static const String _devMachine = 'http://10.61.27.96:8000';

  /// The backend address for the platform the app is running on.
  ///
  /// A browser can do what a compiled app cannot: the page it loaded was
  /// served by the same machine that serves the backend, so the address is
  /// derived at runtime — same host, the backend's port. A web build then
  /// works wherever it is served from (`localhost`, a LAN IP, an emulator),
  /// with no rebuild and no `.env`, which a compiled-in constant cannot do.
  static String get baseUrl {
    if (_override.isNotEmpty) return _override;
    if (!kIsWeb) return _devMachine;
    final page = Uri.base;
    final host = page.host.isEmpty ? '127.0.0.1' : page.host;
    return '${page.scheme}://$host:8000';
  }
}
