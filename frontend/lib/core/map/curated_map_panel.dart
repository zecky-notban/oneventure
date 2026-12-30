import 'package:flutter/material.dart';

import '../../data/oneventure_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import 'oneventure_map.dart';

/// Loads the team's curated places and hands them to [OneVentureMap], keeping the fetch and offline fallback in one place.
class CuratedMapPanel extends StatefulWidget {
  final OneVentureApi api;
  final List<MapMarkerOverlay> markers;
  final List<MapLineOverlay> lines;
  final ValueChanged<MapPlace>? onPlaceTap;
  final ValueChanged<MapMarkerOverlay>? onMarkerTap;
  final ({double latitude, double longitude, double zoom})? initialCamera;
  final ValueChanged<MapViewport>? onViewportChanged;
  final bool interactive;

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
        // Labels do not block the map: show cartography immediately and fill them in when they land.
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

/// Attribution required by OpenMapTiles and OpenStreetMap, rendered in-app so our controls don't cover MapLibre's default button.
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