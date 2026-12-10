import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/date_format.dart';
import '../../core/utils/route_following.dart';
import '../../core/utils/trip_estimator.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../data/app_store.dart';
import '../../data/itinerary_models.dart';
import '../../data/planner_models.dart';

/// Currency, distance, and duration strings shared by the planner screens.
String peso(double amount) => TripEstimator.peso(amount);
String km(double value) => TripEstimator.distance(value);
String minutes(int value) => TripEstimator.duration(value);
String litres(double value) => TripEstimator.litres(value);
String planDate(DateTime date) => formatShortDate(date);

/// Every gas station that sits within a short detour of [itinerary]'s drive,
/// ordered by how far along the route it sits.
///
/// The corridor is measured against the straight chords between the start and
/// the stops — the same model Track uses — so the list is stable and needs no
/// routing request. Gas stations are never trip stops (the backend excludes
/// the category), so this is purely refuelling information.
List<RouteFuelStop> routeFuelStops(ItineraryPlan itinerary) {
  final stations = [
    for (final destination in AppStore.instance.destinations)
      if (destination.isGasStation) destination,
  ];
  if (stations.isEmpty) return const [];

  final path = <({double latitude, double longitude})>[];
  final startLat = itinerary.startLat;
  final startLon = itinerary.startLon;
  if (startLat != null && startLon != null) {
    path.add((latitude: startLat, longitude: startLon));
  }
  for (final stop in itinerary.stops) {
    path.add((latitude: stop.latitude, longitude: stop.longitude));
  }
  if (path.length < 2) return const [];
  return fuelStopsNearRoute(path: path, stations: stations);
}

/// Slider bounds and step for the whole-trip budget range, in pesos.
const double budgetSliderMin = 2000;
const double budgetSliderMax = 50000;
const double budgetSliderStep = 500;

/// The plan's budget as a slider range, kept inside the slider's bounds.
///
/// The ceiling is [TripPreferences.budget]; the floor is the bottom of the
/// range when one is set, otherwise the ceiling itself.
RangeValues budgetRangeFor(TripPreferences prefs) {
  final ceiling =
      prefs.budget.clamp(budgetSliderMin, budgetSliderMax).toDouble();
  final floor = (prefs.hasBudgetRange ? prefs.budgetMin : ceiling)
      .clamp(budgetSliderMin, ceiling)
      .toDouble();
  return RangeValues(floor, ceiling);
}

/// Screen frame for a pushed planner route: back button, title, and the
/// standard page gutter.
class PlannerScaffold extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final List<Widget> actions;
  final Widget? bottomBar;

  const PlannerScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.actions = const [],
    this.bottomBar,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.heading,
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.caption,
              ),
          ],
        ),
        actions: actions,
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.md,
            AppSpacing.screenH,
            (bottomBar == null ? AppSpacing.xl : AppSpacing.lg) +
                bottomInset,
          ),
          children: children,
        ),
      ),
      bottomNavigationBar: bottomBar == null
          ? null
          : Container(
              color: AppColors.background,
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.sm,
                AppSpacing.screenH,
                AppSpacing.md + bottomInset,
              ),
              // Shrink-wrapped: the Scaffold measures its bottom bar with a
              // loose height, and an expanding child inside AppButton would
              // otherwise fill the whole screen and leave the body at 0 px.
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [bottomBar!],
              ),
            ),
    );
  }
}

/// A titled block inside a planner screen.
class PlannerSection extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget child;
  final String? caption;

  const PlannerSection({
    super.key,
    required this.title,
    required this.child,
    this.caption,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: title,
          actionLabel: actionLabel,
          onAction: onAction,
        ),
        if (caption != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(caption!, style: AppType.caption),
        ],
        const SizedBox(height: AppSpacing.md),
        child,
      ],
    );
  }
}

/// Loading state shared by every planner screen.
class PlannerLoading extends StatelessWidget {
  final String message;
  const PlannerLoading({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(message, style: AppType.label)),
        ],
      ),
    );
  }
}

/// Error state with a retry, so a failed mock call is never a dead end.
class PlannerError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const PlannerError({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 20,
                color: AppColors.coral,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(message, style: AppType.bodyStrong)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Try again',
            icon: Icons.refresh_rounded,
            variant: ButtonVariant.secondary,
            onTap: onRetry,
          ),
        ],
      ),
    );
  }
}

/// The empty state shared by the planner screens.
class PlannerEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final bool compact;

  const PlannerEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: icon,
      title: title,
      message: message,
      action: action,
      compact: compact,
    );
  }
}

/// The estimate disclosure. Every planner screen that shows numbers has one,
/// so no figure is mistaken for a verified real-world cost.
class PlannerDemoNote extends StatelessWidget {
  final String label;
  const PlannerDemoNote({
    super.key,
    this.label =
        'Estimates use the latest Admin costs and the fuel model on the '
        'SmarTour server.',
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.info_outline_rounded,
          size: 15,
          color: AppColors.textFaint,
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(label, style: AppType.captionMuted)),
      ],
    );
  }
}

/// A number with its label, used in summary strips.
class PlannerStat extends StatelessWidget {
  final String label;
  final String value;
  final String? note;
  final Color? valueColor;

  const PlannerStat({
    super.key,
    required this.label,
    required this.value,
    this.note,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.toUpperCase(), style: AppType.overline),
        const SizedBox(height: AppSpacing.xs),
        Text(
          value,
          style: AppType.heading.copyWith(color: valueColor),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(note!, style: AppType.captionMuted, maxLines: 2),
        ],
      ],
    );
  }
}

/// A horizontal progress bar for the budget utilisation.
class PlannerProgress extends StatelessWidget {
  final double value;
  final Color color;
  const PlannerProgress({super.key, required this.value, this.color = AppColors.primary});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: AppRadius.allPill,
      child: LinearProgressIndicator(
        minHeight: 8,
        value: value.clamp(0, 1),
        backgroundColor: AppColors.surfaceAlt,
        valueColor: AlwaysStoppedAnimation(color),
      ),
    );
  }
}

/// The step indicator above the planner wizard.
class PlannerStepDots extends StatelessWidget {
  final int count;
  final int current;
  const PlannerStepDots({super.key, required this.count, required this.current});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < count; i++) ...[
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                color: i <= current ? AppColors.primary : AppColors.surfaceAlt,
                borderRadius: AppRadius.allPill,
              ),
            ),
          ),
          if (i < count - 1) const SizedBox(width: AppSpacing.xs),
        ],
      ],
    );
  }
}

/// A labelled counter with minus and plus buttons.
class PlannerCounter extends StatelessWidget {
  final String label;
  final String helper;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  const PlannerCounter({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.helper = '',
    this.min = 1,
    this.max = 12,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppType.bodyStrong),
              if (helper.isNotEmpty)
                Text(helper, style: AppType.captionMuted),
            ],
          ),
        ),
        AppButton.icon(
          icon: Icons.remove_rounded,
          variant: ButtonVariant.secondary,
          tooltip: 'Fewer $label',
          onTap: value <= min ? null : () => onChanged(value - 1),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: AppType.heading,
          ),
        ),
        AppButton.icon(
          icon: Icons.add_rounded,
          variant: ButtonVariant.secondary,
          tooltip: 'More $label',
          onTap: value >= max ? null : () => onChanged(value + 1),
        ),
      ],
    );
  }
}

/// One refuelling option on a planned drive: the station, how far along the
/// route it sits, and its per-station pump price.
class FuelStopCard extends StatelessWidget {
  final RouteFuelStop fuelStop;

  const FuelStopCard({super.key, required this.fuelStop});

  @override
  Widget build(BuildContext context) {
    final station = fuelStop.station;
    final price = AppStore.instance.stationPriceFor(station);
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: AppRadius.allMd,
            ),
            child: const Icon(
              Icons.local_gas_station_rounded,
              size: 18,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  station.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.bodyStrong,
                ),
                const SizedBox(height: 1),
                Text(
                  '${station.town.isEmpty ? 'On the route' : station.town} · '
                  '${km(fuelStop.alongMeters / 1000)} from the start',
                  style: AppType.captionMuted,
                ),
              ],
            ),
          ),
          if (price != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Text(
              '₱${price.toStringAsFixed(2)}/L',
              style: AppType.bodyStrong.copyWith(color: AppColors.primary),
            ),
          ],
        ],
      ),
    );
  }
}
