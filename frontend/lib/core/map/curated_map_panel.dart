import 'package:flutter/material.dart';

import '../../data/oneventure_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import 'oneventure_map.dart';

/// Loads the team's curated places and hands them to [OneVentureMap].
///
/// Split from the map itself so the fetch, the empty state and the offline
/// fallback live in one place. A device that cannot reach the backend still
/// gets a working map of the district — it just has no curated labels on it,
/// which is a far better failure than an error screen where a map should be.
class CuratedMapPanel extends StatefulWidget {
  final OneVentureApi api;
  final List<MapMarkerOverlay> markers;
  final List<MapLineOverlay> lines;
  final ValueChanged<MapPlace>? onPlaceTap;
  final ValueChanged<MapMarkerOverlay>? onMarkerTap;
  final ({double latitude, double longitude, double zoom})? initialCamera;
  final ValueChanged<MapViewport>? onViewportChanged;
  final bool interactive;

  /// Drawn over the map: zoom controls, legends, selection cards.
  final Widget Function(BuildContext context, List<MapPlace> places)? overlayBuilder;

  const CuratedMapPanel({
    super.key,
    required this.api,
    this.markers = const [],
    this.lines = const [],
    this.onPlaceTap,
    this.onMarkerTap,
    this.initialCamera,
    this.onViewportChanged,
    this.interactive = true,
    this.overlayBuilder,
  });

  @override
  State<CuratedMapPanel> createState() => _CuratedMapPanelState();
}

class _CuratedMapPanelState extends State<CuratedMapPanel> {
  late Future<List<MapPlace>> _places;

  @override
  void initState() {
    super.initState();
    _places = widget.api.places();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MapPlace>>(
      future: _places,
      builder: (context, snapshot) {
        // The map does not wait on the labels. Showing cartography immediately
        // and filling the labels in when they land is the whole point of tiles:
        // the base map is never blocked on an API round trip.
        final places = snapshot.data ?? const <MapPlace>[];
        return OneVentureMap(
          places: places,
          markers: widget.markers,
          lines: widget.lines,
          onPlaceTap: widget.onPlaceTap,
          onMarkerTap: widget.onMarkerTap,
          initialCamera: widget.initialCamera,
          onViewportChanged: widget.onViewportChanged,
          interactive: widget.interactive,
          overlay: widget.overlayBuilder?.call(context, places),
        );
      },
    );
  }
}

/// Attribution required by both OpenMapTiles and OpenStreetMap.
///
/// Rendered in-app rather than relying on MapLibre's default button, which sits
/// in the bottom-right corner under our controls and gets covered by them.
class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appColors.background.withValues(alpha: 0.72),
        borderRadius: AppRadius.allPill,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          'OpenFreeMap © OpenMapTiles · Data from © OpenStreetMap contributors',
          style: context.text.captionMuted.copyWith(fontSize: 9),
        ),
      ),
    );
  }
}

/// Zoom controls used to live here, alongside a `_MapMessage` "Load map /
/// Retry" panel for the offline renderer. Both were unreachable — no screen
/// ever built them, because the map is now a live tile surface with its own
/// pinch and double-tap zoom. They were dead map-only UI that read as if the
/// map still needed loading.