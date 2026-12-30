import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/date_format.dart';
import '../../core/utils/route_following.dart';
import '../../core/utils/trip_estimator.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../data/app_store.dart';
import '../../data/itinerary_models.dart';
import '../../data/models.dart';
import '../../data/planner_models.dart';

String peso(double amount) => TripEstimator.peso(amount);
String km(double value) => TripEstimator.distance(value);
String minutes(int value) => TripEstimator.duration(value);
String litres(double value) => TripEstimator.litres(value);
String planDate(DateTime date) => formatShortDate(date);

/// Gas stations near [itinerary]'s drive, in route order; straight-chord corridor matches Track and needs no routing request.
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

List<RouteFuelStop> tripRouteFuelStops(Trip trip) {
  final stations = [
    for (final destination in AppStore.instance.destinations)
      if (destination.isGasStation) destination,
  ];
  if (stations.isEmpty) return const [];

  final path = <({double latitude, double longitude})>[];
  final start = trip.start;
  if (start != null) {
    path.add((latitude: start.latitude, longitude: start.longitude));
  }
  for (final destination in trip.destinations) {
    path.add((
      latitude: destination.latitude,
      longitude: destination.longitude,
    ));
  }
  if (path.length < 2) return const [];
  return fuelStopsNearRoute(path: path, stations: stations);
}

/// Saved trips lack a day split; the trip name ("2-day trip") carries it, [fallbackDays] covers older names.
int savedTripDays(Trip trip, {required int fallbackDays}) {
  final named = RegExp(r'^(\d+)-day').firstMatch(trip.name.trim());
  return int.tryParse(named?.group(1) ?? '') ?? fallbackDays;
}

/// Default meal cost per traveler per day, matching the backend allowance.
const double defaultMealPerDayPerTraveler = 250;

/// Default nightly lodging allowance, matching the backend.
const double defaultLodgingPerNight = 1200;

class SavedTripCost {
  final int travelers;
  final int days;
  final int nights;

  final double food;

  final double transient;

  final double nightly;

  final bool usesDefaultRate;

  const SavedTripCost({
    required this.travelers,
    required this.days,
    required this.nights,
    required this.food,
    required this.transient,
    required this.nightly,
    required this.usesDefaultRate,
  });

  double get total => food + transient;
}

/// Matches the backend's rule: meal allowance floor, N-1 nights at the cheapest catalog rate.
SavedTripCost estimateSavedTripCost(
  Trip trip, {
  required int travelers,
  required int fallbackDays,
}) {
  final days = savedTripDays(trip, fallbackDays: fallbackDays);
  final party = math.max(1, travelers);

  var meals = 0.0;
  var nightly = double.infinity;
  for (final destination in trip.destinations) {
    if (destination.isRestaurant) {
      final category = destination.category.toLowerCase();
      meals +=
          destination.avgMealCostPhp ?? (category.contains('cafe') ? 180 : 250);
    }
    final rate = destination.lodgingCostPerNightPhp;
    if (rate != null && rate > 0) nightly = math.min(nightly, rate);
    for (final option in destination.rates) {
      if (option.pricePerNightPhp > 0) {
        nightly = math.min(nightly, option.pricePerNightPhp);
      }
    }
  }

  final food = math.max(
    meals * party,
    days * party * defaultMealPerDayPerTraveler,
  );
  final nights = days <= 1 ? 0 : days - 1;
  final usesDefaultRate = !nightly.isFinite;
  final rate = usesDefaultRate ? defaultLodgingPerNight : nightly;

  return SavedTripCost(
    travelers: party,
    days: days,
    nights: nights,
    food: food,
    transient: rate * nights,
    nightly: rate,
    usesDefaultRate: usesDefaultRate,
  );
}

/// Turns a planner warning into user-facing copy without internal details.
String plannerWarningText(String warning) {
  final lower = warning.toLowerCase();
  if (lower.contains('fallback') ||
      lower.contains('decision tree') ||
      lower.contains('formula')) {
    return 'Fuel use is estimated from distance and vehicle efficiency.';
  }
  if (lower.contains('backend') ||
      lower.contains('server') ||
      lower.contains('algorithm') ||
      lower.contains('model version')) {
    return 'Some figures are estimated.';
  }
  return warning;
}

const double budgetSliderMin = 2000;
const double budgetSliderMax = 50000;
const double budgetSliderStep = 500;

RangeValues budgetRangeFor(TripPreferences prefs) {
  final ceiling = prefs.budget
      .clamp(budgetSliderMin, budgetSliderMax)
      .toDouble();
  final floor = (prefs.hasBudgetRange ? prefs.budgetMin : ceiling)
      .clamp(budgetSliderMin, ceiling)
      .toDouble();
  return RangeValues(floor, ceiling);
}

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
      backgroundColor: context.appColors.background,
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
              style: context.text.heading,
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.caption,
              ),
          ],
        ),
        actions: actions,
      ),
      body: SafeArea(
        bottom: false,
        // Reading-first: on a wide window the column centres instead of stretching cards edge to edge.
        child: ContentClamp(
          maxWidth: ContentWidth.reading,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              (bottomBar == null ? AppSpacing.xl : AppSpacing.lg) + bottomInset,
            ),
            children: children,
          ),
        ),
      ),
      bottomNavigationBar: bottomBar == null
          ? null
          : Container(
              color: context.appColors.background,
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.sm,
                AppSpacing.screenH,
                AppSpacing.md + bottomInset,
              ),
              // Shrink-wrapped: Scaffold measures its bottom bar loosely, so an expanding child would fill the screen.
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [bottomBar!],
              ),
            ),
    );
  }
}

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
          Text(caption!, style: context.text.caption),
        ],
        const SizedBox(height: AppSpacing.md),
        child,
      ],
    );
  }
}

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
          Expanded(child: Text(message, style: context.text.label)),
        ],
      ),
    );
  }
}

class PlannerError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const PlannerError({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 20,
                color: context.appColors.coral,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(message, style: context.text.bodyStrong)),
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

/// Estimate disclosure so no figure reads as a verified real-world cost.
class PlannerDemoNote extends StatelessWidget {
  final String label;
  const PlannerDemoNote({
    super.key,
    this.label = 'Costs are estimates.',
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline_rounded,
          size: 15,
          color: context.appColors.textFaint,
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(label, style: context.text.captionMuted)),
      ],
    );
  }
}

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
        Text(label.toUpperCase(), style: context.text.overline),
        const SizedBox(height: AppSpacing.xs),
        Text(
          value,
          style: context.text.heading.copyWith(color: valueColor),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(note!, style: context.text.captionMuted, maxLines: 2),
        ],
      ],
    );
  }
}

class PlannerProgress extends StatelessWidget {
  final double value;

  final Color? color;
  const PlannerProgress({
    super.key,
    required this.value,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: AppRadius.allPill,
      child: LinearProgressIndicator(
        minHeight: 8,
        value: value.clamp(0, 1),
        backgroundColor: context.appColors.surfaceAlt,
        valueColor: AlwaysStoppedAnimation(color ?? context.appColors.primary),
      ),
    );
  }
}

class PlannerStepDots extends StatelessWidget {
  final int count;
  final int current;
  const PlannerStepDots({
    super.key,
    required this.count,
    required this.current,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < count; i++) ...[
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                color: i <= current ? context.appColors.primary : context.appColors.surfaceAlt,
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
              Text(label, style: context.text.bodyStrong),
              if (helper.isNotEmpty) Text(helper, style: context.text.captionMuted),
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
            style: context.text.heading,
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

Future<bool> deleteSavedTrip(BuildContext context, Trip trip) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Delete this trip?'),
      content: Text(
        '"${trip.name}" and its stops will be deleted. This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Keep trip'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.appColors.coral),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  AppStore.instance.deleteTrip(trip.id);
  if (context.mounted) showAppSnack(context, 'Deleted "${trip.name}".');
  return true;
}

Future<void> markTripDone(BuildContext context, Trip trip) async {
  if (trip.status == TripStatus.completed) {
    showAppSnack(context, '"${trip.name}" is already done.');
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Mark this trip as done?'),
      content: Text('"${trip.name}" moves to History.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Mark as done'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  AppStore.instance.setTripStatus(trip.id, TripStatus.completed);
  if (context.mounted) {
    showAppSnack(context, 'Marked "${trip.name}" as done.');
  }
}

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
              color: context.appColors.surfaceAlt,
              borderRadius: AppRadius.allMd,
            ),
            child: Icon(
              Icons.local_gas_station_rounded,
              size: 18,
              color: context.appColors.primary,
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
                  style: context.text.bodyStrong,
                ),
                const SizedBox(height: 1),
                Text(
                  '${station.town.isEmpty ? 'On the route' : station.town} · '
                  '${km(fuelStop.alongMeters / 1000)} from the start',
                  style: context.text.captionMuted,
                ),
              ],
            ),
          ),
          if (price != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Text(
              '₱${price.toStringAsFixed(2)}/L',
              style: context.text.bodyStrong.copyWith(color: context.appColors.primary),
            ),
          ],
        ],
      ),
    );
  }
}
