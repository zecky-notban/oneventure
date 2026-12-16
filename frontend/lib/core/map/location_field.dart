import 'package:flutter/material.dart';

import '../../data/gps_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import '../widgets/app_button.dart';
import '../widgets/app_snack_bar.dart';
import 'district_bounds.dart';
import 'location_picker_screen.dart';

/// Form control that replaces hand-typed latitude/longitude.
///
/// Shows the pinned coordinates, opens the full-screen [LocationPickerScreen]
/// to change them, and offers a one-shot "my location" shortcut for an owner
/// standing at their place. The owning form holds the state — this widget
/// reports choices through [onChanged] and shows [errorText] when saving was
/// attempted without a pin.
class LocationField extends StatefulWidget {
  /// Coordinate already on record (editing); null for a new record.
  final double? latitude;
  final double? longitude;

  /// Called with the chosen coordinates after the map picker confirms or the
  /// current-location fix lands inside the district.
  final ValueChanged<PickedLocation> onChanged;

  /// Rendered under the coordinates, e.g. "Pin the location on the map."
  final String? errorText;

  const LocationField({
    super.key,
    required this.onChanged,
    this.latitude,
    this.longitude,
    this.errorText,
  });

  @override
  State<LocationField> createState() => _LocationFieldState();
}

class _LocationFieldState extends State<LocationField> {
  final GpsService _gps = GpsService();
  bool _locating = false;

  bool get _hasPin => widget.latitude != null && widget.longitude != null;

  Future<void> _openPicker() async {
    final picked = await LocationPickerScreen.pick(
      context,
      latitude: widget.latitude,
      longitude: widget.longitude,
    );
    if (picked != null) widget.onChanged(picked);
  }

  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    final fix = await _gps.currentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    if (fix == null || fix.latitude.isNaN) {
      showAppSnack(
        context,
        'Location unavailable. Turn on GPS and allow access, then try again.',
      );
      return;
    }
    if (!DistrictBounds.contains(fix.latitude, fix.longitude)) {
      showAppSnack(context, 'You appear to be outside the First District.');
      return;
    }
    widget.onChanged((latitude: fix.latitude, longitude: fix.longitude));
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.errorText;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: context.appColors.surfaceAlt.withValues(alpha: 0.55),
        borderRadius: AppRadius.allMd,
        border: Border.all(
          color: error == null ? context.appColors.cardBorder : context.appColors.coral,
        ),
      ),
      child: Column(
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
              Text('Location', style: context.text.bodyStrong),
              const Spacer(),
              AppButton(
                label: '',
                icon: Icons.my_location_rounded,
                tooltip: 'Use my current location',
                variant: ButtonVariant.secondary,
                busy: _locating,
                expand: false,
                onTap: _useCurrentLocation,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _hasPin
                ? '${widget.latitude!.toStringAsFixed(5)}, '
                    '${widget.longitude!.toStringAsFixed(5)}'
                : 'No pin yet — choose the exact spot on the map.',
            style: _hasPin ? context.text.numeric : context.text.captionMuted,
          ),
          if (error != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(error, style: context.text.captionIn(context.appColors.coral)),
          ],
          const SizedBox(height: AppSpacing.md),
          AppButton(
            key: const Key('location-pick'),
            label: 'Choose on map',
            icon: Icons.map_rounded,
            variant: ButtonVariant.secondary,
            onTap: _openPicker,
          ),
        ],
      ),
    );
  }
}
