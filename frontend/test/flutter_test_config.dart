import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:oneventure/data/api_client.dart';
import 'package:oneventure/data/route_service.dart';
import 'fake_backend.dart';

/// Global test bootstrap, run once before every test file.
///
/// * Initializes the binding and gives `shared_preferences` a mock store, so
///   the app's device cache works in tests exactly as it does on a device.
/// * Mocks the geolocator platform channel: the app is fully online and asks
///   the OS for one GPS fix on screens that need it, and an unmocked channel
///   would leave that future hanging under the test clock.
/// * Swaps the real transport for an in-memory backend implementing the same
///   FastAPI contract, so the app's HTTP client, parsing, and store logic run
///   against the API shape with no network and no pending timers.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});
  _mockGeolocator();
  ApiClient.debugInstance = ApiClient.forTest(
    httpClient: FakeOneVentureBackend(),
  );
  // No road routing under test: answer 404 so the map draws no line
  // deterministically, with no socket and no pending timeout timer.
  RouteService.debugInstance = RouteService(
    client: MockClient((_) async => http.Response('', 404)),
  );
  await testMain();
}

const _geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');
const _geolocatorUpdatesChannel = MethodChannel(
  'flutter.baseflow.com/geolocator_updates',
);

/// Answers geolocator's platform calls with a fixed Vigan fix.
void _mockGeolocator() {
  final messenger = TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_geolocatorChannel, (call) async {
    switch (call.method) {
      case 'isLocationServiceEnabled':
        return true;
      case 'checkPermission':
      case 'requestPermission':
        return 3; // LocationPermission.always
      case 'getCurrentPosition':
        return {
          'latitude': 17.5754,
          'longitude': 120.3875,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'accuracy': 5.0,
          'altitude': 0.0,
          'altitudeAccuracy': 0.0,
          'heading': 0.0,
          'headingAccuracy': 0.0,
          'speed': 0.0,
          'speedAccuracy': 0.0,
        };
      default:
        return null;
    }
  });
  // The position stream opens cleanly but never emits under test; screens
  // that need a fix use the one-shot path above. Individual tests can still
  // inject synthetic fixes through GpsService.debugInject.
  messenger.setMockMethodCallHandler(_geolocatorUpdatesChannel, (_) async => null);
}
