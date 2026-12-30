import 'package:maplibre_gl/maplibre_gl.dart';

/// The 1st District of Ilocos Sur — the offline asset's `--bounds`; backend writes reject places outside them.
abstract final class DistrictBounds {
  static const double south = 17.4950;
  static const double north = 17.8900;
  static const double west = 120.3400;
  static const double east = 120.5280;

  /// Vigan, the district's centre and default camera target.
  static const LatLng center = LatLng(17.5754, 120.3875);

  /// Not const: `LatLngBounds` validates its corners in an assert, which a const initializer cannot run.
  static final LatLngBounds box = LatLngBounds(
    southwest: LatLng(south, west),
    northeast: LatLng(north, east),
  );

  static const double minZoom = 9.5;

  static const double maxZoom = 18.0;

  static bool contains(double latitude, double longitude) =>
      latitude >= south &&
      latitude <= north &&
      longitude >= west &&
      longitude <= east;
}