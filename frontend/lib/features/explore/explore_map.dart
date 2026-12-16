import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/map/curated_map_panel.dart';
import '../../core/map/district_bounds.dart';
import '../../core/map/oneventure_map.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../data/poi_categories.dart';
import '../../data/oneventure_api.dart';

/// Explore's map: OpenFreeMap tiles with the team's curated places as labels,
/// plus a marker per listed spot that has coordinates.
///
/// Two independent layers, on purpose. The curated places come from `GET /places`
/// and are editorial — the team decides which ones appear and what they are
/// called. The spot markers come from the destination catalog and, when
/// [discover] is on, from `GET /osm/pois` for the visible map area.
class ExploreMap extends StatefulWidget {
  final List<Destination> spots;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final OneVentureApi api;

  /// Load approved POIs for the visible viewport. Off for the small locator
  /// map on the destination detail screen, which should show only that place.
  final bool discover;

  /// Active search and category, forwarded to the discovery endpoint. The
  /// category is the exact backend string (null means everything).
  final String? search;
  final String? category;

  /// Opens the full destination detail screen.
  final ValueChanged<Destination>? onOpenDetails;

  ExploreMap({
    super.key,
    required this.spots,
    required this.selectedId,
    required this.onSelect,
    OneVentureApi? api,
    this.discover = false,
    this.search,
    this.category,
    this.onOpenDetails,
  }) : api = api ?? OneVentureApi.instance;

  @override
  State<ExploreMap> createState() => _ExploreMapState();
}

class _ExploreMapState extends State<ExploreMap> {
  static const int _discoveryLimit = 200;
  static const Duration _viewportDebounce = Duration(milliseconds: 450);

  String? _tappedPlaceId;

  List<Destination> _discovered = const [];
  MapViewport? _viewport;
  Timer? _debounce;
  int _request = 0;
  int _offset = 0;
  int _total = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.discover) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refresh());
      });
    }
  }

  @override
  void didUpdateWidget(ExploreMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.discover) return;
    if (oldWidget.search != widget.search ||
        oldWidget.category != widget.category) {
      _discovered = const [];
      _offset = 0;
      _total = 0;
      _hasMore = false;
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  List<Destination> get _located {
    final byId = <String, Destination>{};
    for (final spot in widget.spots) {
      if (spot.hasLocation) byId[spot.id] = spot;
    }
    if (widget.discover) {
      for (final spot in _discovered) {
        if (spot.hasLocation) byId.putIfAbsent(spot.id, () => spot);
      }
    }
    return byId.values.toList(growable: false);
  }

  Destination? get _selected {
    final id = widget.selectedId;
    if (id == null) return null;
    for (final spot in _located) {
      if (spot.id == id) return spot;
    }
    return null;
  }

  Future<void> _refresh() async {
    if (!widget.discover) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ApiClient.instance.discoverPlaces(
        search: widget.search,
        category: widget.category,
        south: _viewport?.south,
        west: _viewport?.west,
        north: _viewport?.north,
        east: _viewport?.east,
        limit: _discoveryLimit,
      );
      if (!mounted || request != _request) return;
      final items = [
        for (final row in page.items)
          Destination.fromJson(row as Map<String, dynamic>),
      ];
      AppStore.instance.registerDiscoveredDestinations(items);
      setState(() {
        _discovered = items;
        _offset = items.length;
        _total = page.total;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = error is ApiException
            ? error.message
            : 'Could not load places for this area.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await ApiClient.instance.discoverPlaces(
        search: widget.search,
        category: widget.category,
        south: _viewport?.south,
        west: _viewport?.west,
        north: _viewport?.north,
        east: _viewport?.east,
        limit: _discoveryLimit,
        offset: _offset,
      );
      if (!mounted) return;
      final incoming = [
        for (final row in page.items)
          Destination.fromJson(row as Map<String, dynamic>),
      ];
      final known = {for (final spot in _discovered) spot.id};
      final merged = [..._discovered];
      for (final spot in incoming) {
        if (known.add(spot.id)) merged.add(spot);
      }
      AppStore.instance.registerDiscoveredDestinations(incoming);
      setState(() {
        _discovered = merged;
        _offset = merged.length;
        _total = page.total;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  void _onViewportChanged(MapViewport viewport) {
    if (!widget.discover || !viewport.isValid) return;
    _viewport = viewport;
    _debounce?.cancel();
    _debounce = Timer(_viewportDebounce, () {
      if (mounted) unawaited(_refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final located = _located;
    final selected = _selected;

    // With no located spots there is nothing to mark, but the map itself is
    // still worth showing — it is the district, not an error state.
    final palette = context.appColors;
    return CuratedMapPanel(
      api: widget.api,
      markers: [
        for (final spot in located)
          MapMarkerOverlay(
            id: 'spot-${spot.id}',
            latitude: spot.latitude,
            longitude: spot.longitude,
            label: spot.name,
            // Food stays coral, everything else uses the app's primary.
            color: PoiCategories.isFoodDestination(spot)
                ? palette.coral
                : palette.primary,
            selected: spot.id == widget.selectedId,
          ),
      ],
      initialCamera: _cameraFor(located),
      onPlaceTap: _onPlaceTap,
      onMarkerTap: _onMarkerTap,
      onViewportChanged: widget.discover ? _onViewportChanged : null,
      overlayBuilder: (context, places) => Stack(
        children: [
          const Positioned(
            bottom: AppSpacing.sm,
            left: AppSpacing.sm,
            child: MapAttribution(),
          ),
          if (widget.discover && (_loading || _error != null))
            Positioned(
              top: AppSpacing.sm,
              left: AppSpacing.sm,
              right: AppSpacing.sm,
              child: _MapStatusPill(
                loading: _loading,
                error: _error,
                onRetry: _refresh,
              ),
            ),
          if (widget.discover && !_loading && _error == null && _hasMore)
            Positioned(
              top: AppSpacing.sm,
              right: AppSpacing.sm,
              child: _MorePlacesButton(
                loading: _loadingMore,
                total: _total,
                shown: located.length,
                onTap: _loadMore,
              ),
            ),
          if (located.isEmpty && !_loading && _error == null)
            const Positioned.fill(child: _NoSpotsNotice()),
          if (widget.discover && selected != null)
            Positioned(
              left: AppSpacing.sm,
              right: AppSpacing.sm,
              bottom: AppSpacing.xxl,
              // A wide map should not stretch the card into a letterbox
              // banner; a phone-width card stays scannable.
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: _SelectedPoiCard(
                    destination: selected,
                    onClose: () => widget.onSelect(null),
                    onOpenDetails: widget.onOpenDetails == null
                        ? null
                        : () => widget.onOpenDetails!(selected),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _onMarkerTap(MapMarkerOverlay marker) {
    final id = marker.id.startsWith('spot-')
        ? marker.id.substring('spot-'.length)
        : marker.id;
    widget.onSelect(widget.selectedId == id ? null : id);
  }

  void _onPlaceTap(MapPlace place) {
    // Tapping a curated label selects a listing when one shares the name, and
    // otherwise just surfaces which place it is. The curated layer is allowed
    // to name things the listings do not carry.
    setState(() {
      _tappedPlaceId = _tappedPlaceId == place.id ? null : place.id;
    });
    final match = _located.where((s) => s.name == place.name);
    if (match.isNotEmpty) {
      widget.onSelect(match.first.id);
    }
  }

  /// Frames the located spots, or the whole district when there are none.
  ///
  /// Solved from real coordinates so it cannot drift the way a hardcoded
  /// normalised centre did when the map's clip box changed.
  static ({double latitude, double longitude, double zoom}) _cameraFor(
    List<Destination> spots,
  ) {
    if (spots.isEmpty) {
      return (
        latitude: DistrictBounds.center.latitude,
        longitude: DistrictBounds.center.longitude,
        zoom: DistrictBounds.minZoom,
      );
    }
    var minLat = spots.first.latitude;
    var maxLat = minLat;
    var minLon = spots.first.longitude;
    var maxLon = minLon;
    for (final s in spots) {
      final lat = s.latitude;
      final lon = s.longitude;
      minLat = lat < minLat ? lat : minLat;
      maxLat = lat > maxLat ? lat : maxLat;
      minLon = lon < minLon ? lon : minLon;
      maxLon = lon > maxLon ? lon : maxLon;
    }
    // A couple of kilometres of padding, floored at town zoom so a single spot
    // does not slam the camera all the way out to the district view.
    final latSpan = maxLat - minLat;
    final lonSpan = maxLon - minLon;
    final span = latSpan > lonSpan ? latSpan : lonSpan;
    final zoom = span <= 0
        ? 15.0
        : (15.0 - _log2(span / 0.04)).clamp(
            DistrictBounds.minZoom,
            DistrictBounds.maxZoom,
          );
    return (
      latitude: (minLat + maxLat) / 2,
      longitude: (minLon + maxLon) / 2,
      zoom: zoom,
    );
  }

  static double _log2(double v) {
    if (v <= 0) return 0;
    var value = v;
    var result = 0.0;
    while (value > 1) {
      value /= 2;
      result += 1;
    }
    while (value < 1 && value > 0) {
      value *= 2;
      result -= 1;
    }
    return result;
  }
}

class _MapStatusPill extends StatelessWidget {
  final bool loading;
  final String? error;
  final VoidCallback onRetry;

  const _MapStatusPill({
    required this.loading,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (loading && error == null) {
      return const _Pill(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: AppSpacing.sm),
            Text('Loading places…'),
          ],
        ),
      );
    }
    return _Pill(
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 16, color: context.appColors.coral),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              error ?? 'Could not load places.',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _MorePlacesButton extends StatelessWidget {
  final bool loading;
  final int total;
  final int shown;
  final VoidCallback onTap;

  const _MorePlacesButton({
    required this.loading,
    required this.total,
    required this.shown,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _Pill(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$shown of $total'),
          const SizedBox(width: AppSpacing.sm),
          if (loading)
            const SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            TextButton(onPressed: onTap, child: const Text('More')),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final Widget child;

  const _Pill({required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.appColors.background.withValues(alpha: 0.94),
        borderRadius: AppRadius.allPill,
        border: Border.all(color: context.appColors.cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: DefaultTextStyle.merge(style: context.text.caption, child: child),
      ),
    );
  }
}

class _SelectedPoiCard extends StatelessWidget {
  final Destination destination;
  final VoidCallback onClose;
  final VoidCallback? onOpenDetails;

  const _SelectedPoiCard({
    required this.destination,
    required this.onClose,
    required this.onOpenDetails,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  destination.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodyStrong,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: onClose,
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              AppBadge(
                label: destination.category,
                tone: destination.isRestaurant
                    ? BadgeTone.food
                    : BadgeTone.warning,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  destination.town,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.captionMuted,
                ),
              ),
            ],
          ),
          if (destination.description.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              destination.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.caption,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          if (onOpenDetails != null)
            AppButton(
              label: 'Details',
              icon: Icons.info_outline_rounded,
              variant: ButtonVariant.secondary,
              minHeight: 42,
              onTap: onOpenDetails,
            ),
        ],
      ),
    );
  }
}

class _NoSpotsNotice extends StatelessWidget {
  const _NoSpotsNotice();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.screenH),
      child: Align(
        alignment: Alignment.topCenter,
        child: const AppEmptyState(
          compact: true,
          icon: Icons.location_off_outlined,
          title: 'No mapped places yet',
          message: 'These listings do not carry coordinates yet.',
        ),
      ),
    );
  }
}
