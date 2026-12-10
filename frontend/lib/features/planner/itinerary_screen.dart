import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../data/itinerary_models.dart';
import '../../data/planner_service.dart';
import 'budget_screen.dart';
import 'planner_ui.dart';

/// The backend's multi-day itinerary.
///
/// Every day shows its own road legs — including the drive home and the next
/// morning's drive out — so the distance and fuel cover the whole trip.
class ItineraryScreen extends StatefulWidget {
  const ItineraryScreen({super.key});

  @override
  State<ItineraryScreen> createState() => _ItineraryScreenState();
}

class _ItineraryScreenState extends State<ItineraryScreen> {
  final PlannerStore _store = PlannerStore.instance;

  Future<void> _continueToBudget() async {
    if (!_store.hasPlan) await _store.generate();
    if (!mounted || !_store.hasPlan) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const BudgetScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final itinerary = _store.itinerary;
        if (itinerary == null || itinerary.stops.isEmpty) {
          return PlannerScaffold(
            title: 'Itinerary',
            children: [
              PlannerEmpty(
                icon: Icons.route_rounded,
                title: 'Nothing planned yet',
                message: 'Pick destinations first, then SmarTour builds the '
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
          subtitle: '${itinerary.startName ?? prefs.startName} · '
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
                          note: '${itinerary.days.length - 1} '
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
              Expanded(
                child: Text('Day ${day.day}', style: AppType.title),
              ),
              AppBadge(
                label: day.returnsHome ? 'Returns home' : 'Overnight',
                tone: day.returnsHome
                    ? BadgeTone.success
                    : BadgeTone.accent,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${km(day.distanceKm)} · ${day.stops.length} stops'
            '${day.visitMinutes > 0 ? ' · ${minutes(day.visitMinutes)} at stops' : ''}',
            style: AppType.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < day.stops.length; i++) ...[
            if (i > 0) _legBefore(day, day.stops[i]),
            _StopRow(stop: day.stops[i], travelers: travelers),
          ],
          if (!day.returnsHome && day.overnightTown != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                const Icon(Icons.bed_rounded,
                    size: 15, color: AppColors.textFaint),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Overnight in ${day.overnightTown} · '
                    '${peso(day.overnightCost)}',
                    style: AppType.captionMuted,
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
  Widget _legBefore(ItineraryDay day, ItineraryStop stop) {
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
          Container(
            width: 1,
            height: 18,
            color: AppColors.surfaceBorder,
          ),
          const SizedBox(width: AppSpacing.md),
          const Icon(
            Icons.directions_car_rounded,
            size: 13,
            color: AppColors.textFaint,
          ),
          const SizedBox(width: AppSpacing.xs + 2),
          Expanded(
            child: Text(
              '${leg.from} → ${leg.to} · ${km(leg.km)} · '
              '${minutes(leg.minutes)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.captionMuted,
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
            color: AppColors.surfaceAlt,
            borderRadius: AppRadius.allMd,
          ),
          child: Icon(_icon, size: 17, color: AppColors.textSecondary),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                stop.name,
                maxLines: 2,
                style: AppType.bodyStrong,
              ),
              const SizedBox(height: 1),
              Text(
                '${stop.category} · ${stop.town} · '
                '${minutes(stop.visitMinutes)}',
                maxLines: 2,
                style: AppType.captionMuted,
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
                Text(peso(stop.entranceFee * travelers),
                    style: AppType.bodyStrong),
                Text('entrance', style: AppType.captionMuted),
              ],
            ),
          ),
      ],
    );
  }
}
