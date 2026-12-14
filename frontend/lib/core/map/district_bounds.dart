import 'package:maplibre_gl/maplibre_gl.dart';

/// The area oneVenture covers: the 1st District of Ilocos Sur, north to Sinait
/// and south to the Caoayan boundary.
///
/// Two things about these numbers.
///
/// First, provenance. They are the `--bounds` the offline map asset is built
/// with (`tools/build_map.py`), chosen to cover exactly the eleven
/// municipalities the app is about and no further. They are duplicated here
/// because the tile server has no idea they exist, and the camera lock is what
/// stops a user wandering off into Ilocos Norte or the Cordillera mountains.
///
/// Second, they are a hard product boundary, not a hint. A place stored outside
/// them can never be framed, so `backend/src/places/store.py` rejects the write
/// outright. That keeps a typo from becoming a pin that silently sits off-screen
/// forever.
abstract final class DistrictBounds {
  static const double south = 17.4950;
  static const double north = 17.8900;
  static const double west = 120.3400;
  static const double east = 120.5280;

  /// Vigan, the district's centre of gravity and the default camera target.
  static const LatLng center = LatLng(17.5754, 120.3875);

  /// The camera lock. Not const: `LatLngBounds` validates its corners in an
  /// assert, which a const initialiser cannot run.
  static final LatLngBounds box = LatLngBounds(
    southwest: LatLng(south, west),
    northeast: LatLng(north, east),
  );

  /// Whole district on screen.
  static const double minZoom = 9.5;

  /// Street level.
  static const double maxZoom = 18.0;

  static bool contains(double latitude, double longitude) =>
      latitude >= south &&
      latitude <= north &&
      longitude >= west &&
      longitude <= east;
}