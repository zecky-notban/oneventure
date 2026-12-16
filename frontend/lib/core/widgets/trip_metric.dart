import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import '../utils/trip_estimator.dart';

/// One labelled value in a compact trip summary.
///
/// Shared by Itinerary Planning and Trip Tracking so both readouts use a single
/// style instead of each screen re-declaring its own "estimate cell".
class TripMetric extends StatelessWidget {
  final String label;
  final String value;

  /// Optional secondary line under the value, e.g. the fuel cost in pesos.
  final String? detail;

  final IconData? icon;
  final Color? valueColor;

  const TripMetric({
    super.key,
    required this.label,
    required this.value,
    this.detail,
    this.icon,
    this.valueColor,
  });

  /// Fuel consumption and cost as a single reusable metric.
  ///
  /// Both Itinerary Planning and Trip Tracking feed this from the shared
  /// [TripEstimator] / `FuelEstimate` numbers, so the presentation never drifts
  /// from the calculation.
  factory TripMetric.fuel({
    required double litres,
    required double cost,
    String label = 'Fuel',
  }) {
    return TripMetric(
      label: label,
      value: TripEstimator.litres(litres),
      detail: TripEstimator.peso(cost),
      icon: Icons.local_gas_station_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.bodyStrong.copyWith(
            fontSize: 15,
            color: valueColor ?? context.appColors.textPrimary,
          ),
        ),
        if (detail != null) ...[
          const SizedBox(height: 1),
          Text(
            detail!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.captionMuted.copyWith(fontSize: 11),
          ),
        ],
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: context.appColors.textFaint),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.captionMuted.copyWith(fontSize: 11),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Lays [TripMetric]s out in a responsive grid.
///
/// A single row when the width allows it, wrapping to two columns on narrow
/// phones so the values stay readable without overflowing.
class TripMetricGrid extends StatelessWidget {
  final List<TripMetric> metrics;

  /// Minimum width a metric needs before the grid drops a column.
  final double minColumnWidth;

  const TripMetricGrid({
    super.key,
    required this.metrics,
    this.minColumnWidth = 80,
  });

  @override
  Widget build(BuildContext context) {
    if (metrics.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite) {
          return Row(
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.md),
                Expanded(child: metrics[i]),
              ],
            ],
          );
        }
        final columns =
            (maxWidth / minColumnWidth).floor().clamp(1, metrics.length).toInt();
        final width =
            (maxWidth - AppSpacing.md * (columns - 1)) / columns;
        return Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          children: [
            for (final metric in metrics)
              SizedBox(width: width, child: metric),
          ],
        );
      },
    );
  }
}
