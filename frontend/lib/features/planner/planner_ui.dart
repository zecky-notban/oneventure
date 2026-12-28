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

/// Every gas station within a short detour of a saved trip's start-and-stops
/// path, in driving order.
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

/// The number of days a saved trip covers.
///
/// A saved trip keeps its stops but not its day split. The trip name carries
/// the count ("2-day trip"); [fallbackDays] stands in when the name has none.
int savedTripDays(Trip trip, {required int fallbackDays}) {
  final named = RegExp(r'^(\d+)-day').firstMatch(trip.name.trim());
  return int.tryParse(named?.group(1) ?? '') ?? fallbackDays;
}

/// Default meal cost per traveler per day, matching the backend allowance.
const double defaultMealPerDayPerTraveler = 250;

/// Default nightly lodging allowance, matching the backend.
const double defaultLodgingPerNight = 1200;

/// The estimated food and transient cost of a saved trip.
class SavedTripCost {
  final int travelers;
  final int days;
  final int nights;

  /// Meals for the whole trip, estimated from the food stops and the daily
  /// allowance.
  final double food;

  /// Lodging for the trip's nights, estimated from the catalog nightly rates.
  final double transient;

  /// The nightly rate behind [transient].
  final double nightly;

  /// True when no catalog rate priced the nights and the default rate did.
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

/// Estimates the food and transient cost of [trip].
///
/// A saved trip keeps its fuel cost, but not its meal, room, or traveler
/// figures. The estimate follows the backend's rule so it matches a fresh plan
/// of the same stops: a food stop prices one meal per traveler, the trip never
/// pays less than the labelled daily meal allowance, and a trip of N days pays
/// N - 1 nights at the cheapest known nightly rate.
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

/// Slider bounds and step for the whole-trip budget range, in pesos.
const double budgetSliderMin = 2000;
const double budgetSliderMax = 50000;
const double budgetSliderStep = 500;

/// The plan's budget as a slider range, kept inside the slider's bounds.
///
/// The ceiling is [TripPreferences.budget]; the floor is the bottom of the
/// range when one is set, otherwise the ceiling itself.
RangeValues budgetRangeFor(TripPreferences prefs) {
  final ceiling = prefs.budget
      .clamp(budgetSliderMin, budgetSliderMax)
      .toDouble();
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
        // Planner screens are reading-first; on a wide window the column
        // centres instead of stretching cards edge to edge.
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
          Text(caption!, style: context.text.caption),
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
          Expanded(child: Text(message, style: context.text.label)),
        ],
      ),
    );
  }
}

/// Error state with a retry, so a failed mock call is never a dead end.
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

/// A horizontal progress bar for the budget utilisation.
class PlannerProgress extends StatelessWidget {
  final double value;

  /// Bar colour; defaults to the theme's primary when null.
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

/// The step indicator above the planner wizard.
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

/// Confirms, deletes, and reports. The Planner then follows the next saved
/// trip, so every planning tool switches at once.
///
/// Returns true when the trip is gone.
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

/// Marks a saved trip done after a confirmation.
///
/// A done trip moves to History and keeps its saved figures. The Planner and
/// the Track tab still follow it until another trip is selected.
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
