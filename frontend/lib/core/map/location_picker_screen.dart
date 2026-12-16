import 'package:flutter/material.dart';

import '../../data/gps_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import '../widgets/app_button.dart';
import 'curated_map_panel.dart' show MapAttribution;
import 'district_bounds.dart';
import 'oneventure_map.dart';

/// The coordinate a user chose on [LocationPickerScreen].
typedef PickedLocation = ({double latitude, double longitude});

/// Full-screen map for choosing where a place sits.
///
/// Replaces typing latitude/longitude by hand: the user pans and zooms the
/// district map and taps the exact spot, or taps "My location" when standing
/// at the place. The camera is not bounded to the district (see
/// [DistrictBounds] for why that cannot work with the zoom floor), so taps
/// outside the district are refused here — a pin the map could never frame
/// again is worse than no pin.
class LocationPickerScreen extends StatefulWidget {
  final String title;

  /// Coordinate already on record (editing) — starts pinned and framed.
  final double? initialLatitude;
  final double? initialLongitude;

  const LocationPickerScreen({
    super.key,
    this.title = 'Choose location',
    this.initialLatitude,
    this.initialLongitude,
  });

  /// Opens the picker and resolves with the chosen coordinates, or null when
  /// the user backed out without confirming a pin.
  static Future<PickedLocation?> pick(
    BuildContext context, {
    String title = 'Choose location',
    double? latitude,
    double? longitude,
  }) {
    return Navigator.of(context).push<PickedLocation>(
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(
          title: title,
          initialLatitude: latitude,
          initialLongitude: longitude,
        ),
      ),
    );
  }

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  final GpsService _gps = GpsService();
  final GlobalKey<OneVentureMapState> _mapKey = GlobalKey();

  double? _latitude;
  double? _longitude;
  bool _locating = false;
  String? _hint;

  bool get _hasPin => _latitude != null && _longitude != null;

  @override
  void initState() {
    super.initState();
    _latitude = widget.initialLatitude;
    _longitude = widget.initialLongitude;
  }

  void _setPin(double latitude, double longitude) {
    if (!DistrictBounds.contains(latitude, longitude)) {
      setState(() {
        _hint =
            'That spot is outside the First District of Ilocos Sur. '
            'Pin a place within it.';
      });
      return;
    }
    setState(() {
      _latitude = latitude;
      _longitude = longitude;
      _hint = null;
    });
  }

  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _hint = null;
    });
    final fix = await _gps.currentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    if (fix == null || fix.latitude.isNaN) {
      setState(() {
        _hint =
            'Location unavailable. Turn on GPS and allow access, then try again.';
      });
      return;
    }
    _setPin(fix.latitude, fix.longitude);
    // Only flies when the map has loaded; before that the initial camera is
    // already close enough to work from.
    if (_hasPin) {
      _mapKey.currentState?.flyTo(fix.latitude, fix.longitude, zoom: 16);
    }
  }

  void _confirm() {
    if (!_hasPin) return;
    Navigator.of(context).pop((latitude: _latitude!, longitude: _longitude!));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.title, style: context.text.heading),
      ),
      body: OneVentureMap(
        key: _mapKey,
        markers: _hasPin
            ? [
                MapMarkerOverlay(
                  id: 'picked-location',
                  latitude: _latitude!,
                  longitude: _longitude!,
                  label: 'Chosen location',
                  color: context.appColors.primary,
                  selected: true,
                ),
              ]
            : const [],
        onMapTap: _setPin,
        initialCamera: (
          latitude: _latitude ?? DistrictBounds.center.latitude,
          longitude: _longitude ?? DistrictBounds.center.longitude,
          zoom: _hasPin ? 16.0 : DistrictBounds.minZoom + 2,
        ),
        overlay: _overlay(),
      ),
    );
  }

  Widget _overlay() {
    return Stack(
      children: [
        const Positioned(
          top: AppSpacing.sm,
          left: AppSpacing.sm,
          child: MapAttribution(),
        ),
        Positioned(
          left: AppSpacing.md,
          right: AppSpacing.md,
          bottom: AppSpacing.md,
          child: _confirmCard(),
        ),
      ],
    );
  }

  Widget _confirmCard() {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: AppRadius.allLg,
        border: Border.all(color: context.appColors.cardBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.location_on_rounded,
                size: 18,
                color: context.appColors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  _hasPin
                      ? '${_latitude!.toStringAsFixed(5)}, '
                          '${_longitude!.toStringAsFixed(5)}'
                      : 'Tap the map to drop the pin',
                  style: _hasPin ? context.text.numeric : context.text.captionMuted,
                ),
              ),
            ],
          ),
          if (_hint != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(_hint!, style: context.text.captionIn(context.appColors.coral)),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  key: const Key('location-use-current'),
                  label: 'My location',
                  icon: Icons.my_location_rounded,
                  variant: ButtonVariant.secondary,
                  busy: _locating,
                  onTap: _useCurrentLocation,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  key: const Key('location-confirm'),
                  label: 'Use this spot',
                  icon: Icons.check_rounded,
                  onTap: _hasPin ? _confirm : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
