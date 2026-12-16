import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/trip_estimator.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../data/itinerary_models.dart';
import '../../data/models.dart';
import '../../data/planner_service.dart';
import 'budget_screen.dart';
import 'planner_ui.dart';

/// The backend's multi-day itinerary.
///
/// Every day shows its own road legs — including the drive home and the next
/// morning's drive out — so the distance and fuel cover the whole trip.
class ItineraryScreen extends StatefulWidget {
  /// Shows the trip selected in the Planner instead of the draft plan.
  final bool showSavedTrip;

  const ItineraryScreen({super.key, this.showSavedTrip = false});

  @override
  State<ItineraryScreen> createState() => _ItineraryScreenState();
}

class _ItineraryScreenState extends State<ItineraryScreen> {
  final PlannerStore _store = PlannerStore.instance;

  Future<void> _continueToBudget() async {
    if (!_store.hasPlan) await _store.generate();
    if (!mounted || !_store.hasPlan) return;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const BudgetScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final saved = _store.selectedPlan;
        if (widget.showSavedTrip && saved != null) {
          return _savedTripView(saved);
        }
        final itinerary = _store.itinerary;
        if (itinerary == null || itinerary.stops.isEmpty) {
          return PlannerScaffold(
            title: 'Itinerary',
            children: [
              PlannerEmpty(
                icon: Icons.route_rounded,
                title: 'Nothing planned yet',
                message:
                    'Pick destinations first, then oneVenture builds the '
                    'day-by-day route.',
                action: AppButton(
                  label: 'Build the itinerary',
                  icon: Icons.auto_awesome_rounded,
                  busy: _store.generating,
                  onTap: () => _store.generate(),
                ),
              ),
            ],
          );
        }
        final prefs = _store.preferences;
        final vehicle = prefs.vehicle;
        return PlannerScaffold(
          title: '${itinerary.days.length}-day itinerary',
          subtitle:
              '${itinerary.startName ?? prefs.startName} · '
              '${itinerary.travelers} travelers · best route',
          bottomBar: AppButton(
            label: 'Continue to budget',
            icon: Icons.arrow_forward_rounded,
            onTap: _continueToBudget,
          ),
          children: [
            AppCard(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: PlannerStat(
                          label: 'Total distance',
                          value: km(itinerary.distanceKm),
                          note: 'Every leg, including the return home',
                        ),
                      ),
                      Expanded(
                        child: PlannerStat(
                          label: 'Travel time',
                          value: minutes(itinerary.travelTimeMin),
                          note: 'Driving time on the road',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: PlannerStat(
                          label: 'Fuel',
                          value: litres(itinerary.fuelLitres),
                          note: vehicle?.type ?? 'Server prediction',
                        ),
                      ),
                      Expanded(
                        child: PlannerStat(
                          label: 'Stops',
                          value: '${itinerary.stops.length}',
                          note:
                              '${itinerary.days.length - 1} '
                              '${itinerary.days.length - 1 == 1 ? 'night' : 'nights'}',
                        ),
                      ),
                    ],
                  ),
                  if (itinerary.usedFallback) ...[
                    const SizedBox(height: AppSpacing.md),
                    AppBadge(
                      label: 'Fuel uses the labelled formula fallback',
                      tone: BadgeTone.warning,
                      icon: Icons.info_outline_rounded,
                    ),
                  ] else ...[
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (itinerary.builtWithDecisionTree)
                          const AppBadge(
                            label: 'Plan built with the Decision Tree',
                            tone: BadgeTone.success,
                            icon: Icons.account_tree_rounded,
                          ),
                        if (itinerary.pricedAtRouteStation &&
                            itinerary.fuelPrice?.stationName != null)
                          AppBadge(
                            label:
                                'Fuel priced at '
                                '${itinerary.fuelPrice!.stationName} · '
                                '₱${itinerary.fuelPrice!.pricePerLitre.toStringAsFixed(2)}/L',
                            tone: BadgeTone.accent,
                            icon: Icons.local_gas_station_rounded,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            for (final day in itinerary.days) ...[
              _DayCard(day: day, travelers: itinerary.travelers),
              const SizedBox(height: AppSpacing.md),
            ],
            ..._fuelStopSection(itinerary),
            const SizedBox(height: AppSpacing.sm),
            const PlannerDemoNote(),
          ],
        );
      },
    );
  }

  /// Every gas station that sits within a short detour of the planned drive,
  /// ordered by how far along the route it sits.
  ///
  /// The corridor is measured against the straight chords between the start
  /// and the stops — the same model Track uses — so the list is stable and
  /// needs no routing request. Gas stations are never trip stops (the backend
  /// excludes them), so this section is purely refuelling information.
  List<Widget> _fuelStopSection(ItineraryPlan itinerary) {
    final fuelStops = routeFuelStops(itinerary);
    if (fuelStops.isEmpty) return const [];

    return [
      PlannerSection(
        title: 'Fuel along the route',
        caption:
            'Gas stations within a short detour of the drive, in driving '
            'order. Prices are the per-station pump prices the Admin sets.',
        child: Column(
          children: [
            for (final fuelStop in fuelStops)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: FuelStopCard(fuelStop: fuelStop),
              ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
    ];
  }

  /// The saved trip selected in the Planner: its days, with the figures the
  /// backend stored when the plan was saved.
  Widget _savedTripView(Trip trip) {
    final days = _savedDays(trip);
    return PlannerScaffold(
      title: trip.name,
      subtitle: 'Saved trip · ${planDate(trip.createdAt)}',
      children: [
        AppCard(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: PlannerStat(
                      label: 'Total distance',
                      value: km(trip.totalDistanceKm),
                      note: 'Every leg in the saved trip',
                    ),
                  ),
                  Expanded(
                    child: PlannerStat(
                      label: 'Travel time',
                      value: minutes(trip.travelTimeMin),
                      note: 'Driving time on the road',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: PlannerStat(
                      label: 'Fuel',
                      value: litres(trip.predictedFuelL),
                      note: trip.vehicle.type,
                    ),
                  ),
                  Expanded(
                    child: PlannerStat(
                      label: 'Fuel cost',
                      value: peso(trip.expense),
                      note: '₱${trip.fuelPricePerLitre.toStringAsFixed(2)}/L',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'Trip per day',
          caption: days.isEmpty
              ? 'Build a new plan to add stops to this trip.'
              : 'The saved stops, in order, spread over the days of the trip.',
          child: days.isEmpty
              ? const PlannerEmpty(
                  icon: Icons.route_rounded,
                  title: 'No stops saved',
                  message: 'Build a new plan to add stops to this trip.',
                  compact: true,
                )
              : Column(
                  children: [
                    for (final day in days) ...[
                      _SavedDayCard(day: day),
                      const SizedBox(height: AppSpacing.md),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const PlannerDemoNote(),
      ],
    );
  }
}

/// One driving leg between two points of a saved trip.
class _SavedLeg {
  final String from;
  final String to;
  final double km;
  final int minutes;

  const _SavedLeg({
    required this.from,
    required this.to,
    required this.km,
    required this.minutes,
  });
}

/// One day of a saved trip.
class _SavedDay {
  final int day;
  final List<Destination> stops;

  /// The leg that arrives at each stop, in the same order as [stops]. Null on
  /// the first stop when the trip has no start point.
  final List<_SavedLeg?> legs;
  final double distanceKm;
  final bool returnsHome;
  final String? overnightTown;

  /// Order number of the first stop, kept global across the days.
  final int firstOrder;

  const _SavedDay({
    required this.day,
    required this.stops,
    required this.legs,
    required this.distanceKm,
    required this.returnsHome,
    required this.firstOrder,
    this.overnightTown,
  });
}

/// The stops of a saved trip, spread over its days.
///
/// A saved trip keeps its stops but not its day split. The trip name carries
/// the day count ("2-day trip"), and the Planner days stand in when it does
/// not. A trip never shows more days than it has stops.
List<_SavedDay> _savedDays(Trip trip) {
  final destinations = trip.destinations;
  if (destinations.isEmpty) return const [];

  final wanted = savedTripDays(
    trip,
    fallbackDays: PlannerStore.instance.preferences.days,
  );
  final days = wanted.clamp(1, destinations.length);

  final start = trip.start;
  final places = <Destination>[?start, ...destinations];
  final offset = start == null ? 0 : 1;
  final legs = <_SavedLeg>[];
  for (var i = 0; i + 1 < places.length; i++) {
    final legKm = TripEstimator.distanceKm(places[i], places[i + 1]);
    legs.add(
      _SavedLeg(
        from: places[i].name,
        to: places[i + 1].name,
        km: legKm,
        minutes: math.max(
          1,
          (legKm / TripEstimator.averageSpeedKmh * 60).round(),
        ),
      ),
    );
  }

  /// Stops are spread evenly and in order, the same way the backend splits a
  /// generated itinerary.
  int dayOf(int index) =>
      math.min(days - 1, index * days ~/ destinations.length);

  final result = <_SavedDay>[];
  var order = 1;
  for (var day = 0; day < days; day++) {
    final dayStops = <Destination>[];
    final dayLegs = <_SavedLeg?>[];
    for (var s = 0; s < destinations.length; s++) {
      if (dayOf(s) != day) continue;
      dayStops.add(destinations[s]);
      final arriving = s + offset - 1;
      dayLegs.add(arriving < 0 ? null : legs[arriving]);
    }
    final last = day == days - 1;
    final town = dayStops.isEmpty ? '' : dayStops.last.town;
    result.add(
      _SavedDay(
        day: day + 1,
        stops: dayStops,
        legs: dayLegs,
        distanceKm: dayLegs.fold<double>(0, (sum, leg) => sum + (leg?.km ?? 0)),
        returnsHome: last,
        firstOrder: order,
        overnightTown: last || town.isEmpty ? null : town,
      ),
    );
    order += dayStops.length;
  }
  return result;
}

/// One day of a saved trip, with the legs that arrive at its stops.
class _SavedDayCard extends StatelessWidget {
  final _SavedDay day;

  const _SavedDayCard({required this.day});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Day ${day.day}', style: context.text.title)),
              AppBadge(
                label: day.returnsHome ? 'Last day' : 'Overnight',
                tone: day.returnsHome ? BadgeTone.success : BadgeTone.accent,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${km(day.distanceKm)} · ${day.stops.length} '
            '${day.stops.length == 1 ? 'stop' : 'stops'}',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < day.stops.length; i++) ...[
            if (day.legs[i] != null) _SavedLegRow(leg: day.legs[i]!),
            _SavedStopRow(destination: day.stops[i], index: day.firstOrder + i),
            if (i < day.stops.length - 1) const SizedBox(height: AppSpacing.sm),
          ],
          if (day.overnightTown != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Icon(
                  Icons.bed_rounded,
                  size: 15,
                  color: context.appColors.textFaint,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Overnight in ${day.overnightTown}',
                    style: context.text.captionMuted,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The road leg that arrives at the next stop.
class _SavedLegRow extends StatelessWidget {
  final _SavedLeg leg;

  const _SavedLegRow({required this.leg});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 15, bottom: AppSpacing.xs),
      child: Row(
        children: [
          Container(width: 1, height: 18, color: context.appColors.surfaceBorder),
          const SizedBox(width: AppSpacing.md),
          Icon(
            Icons.directions_car_rounded,
            size: 13,
            color: context.appColors.textFaint,
          ),
          const SizedBox(width: AppSpacing.xs + 2),
          Expanded(
            child: Text(
              '${leg.from} → ${leg.to} · ${km(leg.km)} · '
              '${minutes(leg.minutes)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.captionMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// One stop of a saved trip, in planner order.
class _SavedStopRow extends StatelessWidget {
  final Destination destination;
  final int index;

  const _SavedStopRow({required this.destination, required this.index});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.appColors.surfaceAlt,
            borderRadius: AppRadius.allMd,
          ),
          child: Text('$index', style: context.text.caption),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(destination.name, style: context.text.bodyStrong),
              const SizedBox(height: 1),
              Text(
                '${destination.category} · ${destination.town}',
                style: context.text.captionMuted,
              ),
            ],
          ),
        ),
        if ((destination.entranceFeePhp ?? 0) > 0)
          Text(peso(destination.entranceFeePhp!), style: context.text.caption),
      ],
    );
  }
}

class _DayCard extends StatelessWidget {
  final ItineraryDay day;
  final int travelers;

  const _DayCard({required this.day, required this.travelers});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Day ${day.day}', style: context.text.title)),
              AppBadge(
                label: day.returnsHome ? 'Returns home' : 'Overnight',
                tone: day.returnsHome ? BadgeTone.success : BadgeTone.accent,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${km(day.distanceKm)} · ${day.stops.length} stops'
            '${day.visitMinutes > 0 ? ' · ${minutes(day.visitMinutes)} at stops' : ''}',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < day.stops.length; i++) ...[
            if (i > 0) _legBefore(context, day, day.stops[i]),
            _StopRow(stop: day.stops[i], travelers: travelers),
          ],
          if (!day.returnsHome && day.overnightTown != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Icon(
                  Icons.bed_rounded,
                  size: 15,
                  color: context.appColors.textFaint,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Overnight in ${day.overnightTown} · '
                    '${peso(day.overnightCost)}',
                    style: context.text.captionMuted,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// The road leg that arrives at [stop], if the day has one.
  Widget _legBefore(BuildContext context, ItineraryDay day, ItineraryStop stop) {
    ItineraryLeg? leg;
    for (final candidate in day.legs) {
      if (candidate.to == stop.name) {
        leg = candidate;
        break;
      }
    }
    if (leg == null) return const SizedBox(height: AppSpacing.xs);
    return Padding(
      padding: const EdgeInsets.only(left: 15),
      child: Row(
        children: [
          Container(width: 1, height: 18, color: context.appColors.surfaceBorder),
          const SizedBox(width: AppSpacing.md),
          Icon(
            Icons.directions_car_rounded,
            size: 13,
            color: context.appColors.textFaint,
          ),
          const SizedBox(width: AppSpacing.xs + 2),
          Expanded(
            child: Text(
              '${leg.from} → ${leg.to} · ${km(leg.km)} · '
              '${minutes(leg.minutes)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.captionMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _StopRow extends StatelessWidget {
  final ItineraryStop stop;
  final int travelers;

  const _StopRow({required this.stop, required this.travelers});

  IconData get _icon {
    final category = stop.category.toLowerCase();
    if (category.contains('restaurant') || category.contains('cafe')) {
      return Icons.restaurant_rounded;
    }
    return Icons.place_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: context.appColors.surfaceAlt,
            borderRadius: AppRadius.allMd,
          ),
          child: Icon(_icon, size: 17, color: context.appColors.textSecondary),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(stop.name, maxLines: 2, style: context.text.bodyStrong),
              const SizedBox(height: 1),
              Text(
                '${stop.category} · ${stop.town} · '
                '${minutes(stop.visitMinutes)}',
                maxLines: 2,
                style: context.text.captionMuted,
              ),
            ],
          ),
        ),
        if (stop.entranceFee > 0)
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  peso(stop.entranceFee * travelers),
                  style: context.text.bodyStrong,
                ),
                Text('entrance', style: context.text.captionMuted),
              ],
            ),
          ),
      ],
    );
  }
}
