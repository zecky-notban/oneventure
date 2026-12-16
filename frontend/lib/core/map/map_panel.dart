import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import '../widgets/app_button.dart';
import 'map_camera.dart';
import 'map_data.dart';
import 'map_painter.dart';
import 'map_style.dart';
import 'smart_map.dart';

/// Loads the map asset once and renders it, with loading and error states.
///
/// Screens use this rather than [SmartTourMap] directly so the 3.8 MB decode
/// only ever happens once per process and no screen has to think about the
/// loading lifecycle.
class MapPanel extends StatefulWidget {
  final List<MapMarkerOverlay> markers;

  /// Builds markers once the [MapData] is available.
  ///
  /// Preferred over [markers] when the markers depend on the projection,
  /// which is only known after the blob decodes.
  final List<MapMarkerOverlay> Function(MapData data)? markerBuilder;

  /// Called when an app marker is tapped.
  final ValueChanged<MapMarkerOverlay>? onMarkerTap;

  /// Builds the initial camera once the [MapData] is available, for framing
  /// on something derived from the data rather than a hardcoded point.
  final MapCamera? Function(MapData data)? focusBuilder;

  /// Shows a MapSelection sheet when a base feature is tapped.
  final ValueChanged<MapSelection?>? onSelect;

  final bool showLabels;
  final bool interactive;

  /// Simple initial focus in normalised 0..1 coordinates. Ignored when
  /// [focusBuilder] is supplied.
  final ({double x, double y})? focus;

  final double focusZoom;

  /// Bottom padding so the app can inset the map for a bottom sheet.
  final double bottomInset;

  const MapPanel({
    super.key,
    this.markers = const [],
    this.markerBuilder,
    this.onMarkerTap,
    this.focusBuilder,
    this.onSelect,
    this.showLabels = true,
    this.interactive = true,
    this.focus,
    this.focusZoom = 15.0,
    this.bottomInset = 0,
  });

  @override
  State<MapPanel> createState() => MapPanelState();
}

class MapPanelState extends State<MapPanel> {
  Future<MapData>? _future;
  final GlobalKey<SmartTourMapState> _mapKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _future = MapDataLoader.load();
  }

  /// Pans the map to a normalised world position. Returns false if the map is
  /// not ready yet.
  bool showAt(double x, double y, {double? zoom}) {
    final state = _mapKey.currentState;
    if (state == null || !state.mounted) return false;
    state.flyTo(x, y, zoom: zoom);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MapData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _MapMessage(
            icon: Icons.map_outlined,
            title: 'Map unavailable',
            body: 'The offline map could not be loaded.',
            actionLabel: 'Retry',
            onAction: () => setState(() {
              MapDataLoader.clearCache();
              _future = MapDataLoader.load();
            }),
          );
        }

        if (!snapshot.hasData) {
          return const _MapMessage(
            icon: Icons.map_outlined,
            title: 'Loading map',
            body: 'Preparing offline cartography…',
            showSpinner: true,
          );
        }

        final data = snapshot.data!;
        final camera = widget.focusBuilder?.call(data) ??
            (widget.focus == null
                ? null
                : MapCamera(
                    centerX: widget.focus!.x,
                    centerY: widget.focus!.y,
                    scale: _pow2(widget.focusZoom),
                  ));
        return SmartTourMap(
          key: _mapKey,
          data: data,
          markers: widget.markerBuilder?.call(data) ?? widget.markers,
          onMarkerTap: widget.onMarkerTap,
          onSelect: widget.onSelect,
          showLabels: widget.showLabels,
          interactive: widget.interactive,
          initialCamera: camera,
          bottomInset: widget.bottomInset,
        );
      },
    );
  }
}

double _pow2(double zoom) => math.pow(2.0, zoom).toDouble();

class _MapMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final bool showSpinner;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _MapMessage({
    required this.icon,
    required this.title,
    required this.body,
    this.showSpinner = false,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: MapPalette.of(Theme.of(context).brightness).backdrop,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showSpinner)
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: context.appColors.primary,
                  ),
                )
              else
                Icon(icon, size: 26, color: context.appColors.textFaint),
              const SizedBox(height: AppSpacing.md),
              Text(title, style: context.text.bodyStrong),
              const SizedBox(height: AppSpacing.xs),
              Text(body, textAlign: TextAlign.center, style: context.text.caption),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: AppSpacing.lg),
                SizedBox(
                  width: 160,
                  child: AppButton(
                    label: actionLabel!,
                    variant: ButtonVariant.secondary,
                    onTap: onAction,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Builds a marker overlay for anything with coordinates.
///
/// [color] defaults to the palette's primary resolved by the caller; a null
/// here falls back to the brand rose so the marker stays visible anywhere.
MapMarkerOverlay markerFor(
  MapData data,
  double? latitude,
  double? longitude,
  String label, {
  Color? color,
  bool selected = false,
}) {
  return MapMarkerOverlay(
    x: data.nxForLon(longitude ?? 0),
    y: data.nyForLat(latitude ?? 0),
    label: label,
    color: color ?? const Color(0xFFC42A61),
    selected: selected,
  );
}
