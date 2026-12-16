import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/trip_estimator.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../data/gps_service.dart';
import '../../data/models.dart';
import '../../data/planner_service.dart';
import 'planner_ui.dart';

/// One leg of the simulated route.
typedef _MonitorLeg = ({String to, double km, int minutes});

/// Active travel monitoring, driven by a simulated GPS for now.
///
/// The simulation advances along the backend's planned legs, so the screen
/// shows the same state a real GPS will later: the current leg, the distance
/// left, the stops completed, and the stops still ahead.
class MonitoringScreen extends StatefulWidget {
  const MonitoringScreen({super.key});

  @override
  State<MonitoringScreen> createState() => _MonitoringScreenState();
}

class _MonitoringScreenState extends State<MonitoringScreen> {
  final PlannerStore _store = PlannerStore.instance;
  Timer? _timer;
  double _progress = 0;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (!mounted || _paused) return;
      setState(() {
        _progress = math.min(1, _progress + 0.012);
      });
      if (_progress >= 1) _timer?.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    setState(() {
      _progress = 0;
      _paused = false;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _paused) return;
      setState(() => _progress = math.min(1, _progress + 0.012));
      if (_progress >= 1) _timer?.cancel();
    });
  }

  /// Legs of the saved trip, in stop order.
  ///
  /// The saved trip stores the stops and the total distance, not the road
  /// geometry. The total is spread across the legs in proportion to the
  /// straight-line chords, so the progress bar still ends at the saved total.
  List<_MonitorLeg> _tripLegs(Trip trip) {
    final stops = trip.destinations;
    if (stops.isEmpty) return const [];
    final start = trip.start;
    final origin = start != null
        ? (latitude: start.latitude, longitude: start.longitude)
        : (latitude: stops.first.latitude, longitude: stops.first.longitude);
    final targets = start != null ? stops : stops.skip(1).toList();
    if (targets.isEmpty) return const [];

    final straight = <double>[];
    var totalMeters = 0.0;
    var previous = origin;
    for (final destination in targets) {
      final meters = distanceMeters(
        GpsFix(
          latitude: previous.latitude,
          longitude: previous.longitude,
          speedMps: 0,
          accuracyM: 0,
        ),
        GpsFix(
          latitude: destination.latitude,
          longitude: destination.longitude,
          speedMps: 0,
          accuracyM: 0,
        ),
      );
      straight.add(meters);
      totalMeters += meters;
      previous = (
        latitude: destination.latitude,
        longitude: destination.longitude,
      );
    }

    final scale = totalMeters <= 0
        ? 0.0
        : trip.totalDistanceKm * 1000 / totalMeters;
    return [
      for (var i = 0; i < targets.length; i++)
        (
          to: targets[i].name,
          km: straight[i] * scale / 1000,
          minutes: scale <= 0
              ? 0
              : ((straight[i] * scale / 1000) /
                          TripEstimator.averageSpeedKmh *
                      60)
                  .round(),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final trip = _store.selectedPlan;
        final itinerary = _store.itinerary;
        final hasTrip = trip != null && trip.destinations.isNotEmpty;
        if (!hasTrip && (itinerary == null || itinerary.stops.isEmpty)) {
          return PlannerScaffold(
            title: 'Travel monitoring',
            children: [
              const PlannerEmpty(
                icon: Icons.near_me_rounded,
                title: 'No active trip',
                message: 'Select a trip in the Planner, or build an '
                    'itinerary, then monitoring follows its stops.',
              ),
            ],
          );
        }

        final legs = hasTrip
            ? _tripLegs(trip)
            : <_MonitorLeg>[
                for (final leg in itinerary!.legs)
                  (to: leg.to, km: leg.km, minutes: leg.minutes),
              ];
        final totalKm =
            hasTrip ? trip.totalDistanceKm : itinerary!.distanceKm;
        final travelled = totalKm * _progress;
        var cumulative = 0.0;
        _MonitorLeg? current;
        var remainingMinutes = 0;
        final completed = <String>[];
        final upcoming = <String>[];
        for (final leg in legs) {
          final end = cumulative + leg.km;
          if (travelled >= end) {
            completed.add(leg.to);
          } else {
            upcoming.add(leg.to);
            remainingMinutes += leg.minutes;
            current ??= leg;
          }
          cumulative = end;
        }
        final remainingKm = math.max(0.0, totalKm - travelled);
        final arrived = _progress >= 1;
        final startName = hasTrip
            ? (trip.start?.name ?? _store.preferences.startName)
            : (itinerary!.startName ?? _store.preferences.startName);

        return PlannerScaffold(
          title: 'Travel monitoring',
          subtitle: 'Simulated GPS · trip in progress',
          actions: [
            IconButton(
              tooltip:
                  _paused ? 'Resume the simulation' : 'Pause the simulation',
              onPressed: () => setState(() => _paused = !_paused),
              icon: Icon(
                _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              ),
            ),
            IconButton(
              tooltip: 'Restart the simulation',
              onPressed: _restart,
              icon: const Icon(Icons.restart_alt_rounded),
            ),
          ],
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      StatusDot(
                        label: 'Simulated GPS',
                        color: context.appColors.coral,
                      ),
                      const Spacer(),
                      AppBadge(
                        label: arrived ? 'Arrived' : 'On the road',
                        tone: arrived ? BadgeTone.success : BadgeTone.accent,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    arrived
                        ? 'Back at $startName'
                        : current == null
                            ? 'Waiting for the route'
                            : 'Heading to ${current.to}',
                    style: context.text.title,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${km(travelled)} of ${km(totalKm)} · '
                    '${minutes(remainingMinutes)} remaining',
                    style: context.text.caption,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  PlannerProgress(value: _progress),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: PlannerStat(
                          label: 'Distance left',
                          value: km(remainingKm),
                          note: 'To the starting location',
                        ),
                      ),
                      Expanded(
                        child: PlannerStat(
                          label: 'Stops done',
                          value: '${completed.length}/${legs.length}',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            PlannerSection(
              title: 'Completed',
              child: completed.isEmpty
                  ? const PlannerEmpty(
                      icon: Icons.check_circle_outline_rounded,
                      title: 'Nothing completed yet',
                      message: 'Stops appear here as the simulated trip '
                          'reaches them.',
                      compact: true,
                    )
                  : Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        for (final name in completed)
                          AppBadge(
                            label: name,
                            tone: BadgeTone.success,
                            icon: Icons.check_rounded,
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: AppSpacing.lg),
            PlannerSection(
              title: 'Upcoming',
              child: upcoming.isEmpty
                  ? const PlannerEmpty(
                      icon: Icons.flag_rounded,
                      title: 'Trip complete',
                      message: 'Every stop on the itinerary has been reached.',
                      compact: true,
                    )
                  : Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        for (final name in upcoming.take(8))
                          AppBadge(label: name),
                      ],
                    ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Back to the planner',
              icon: Icons.arrow_back_rounded,
              variant: ButtonVariant.secondary,
              onTap: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: AppSpacing.lg),
            const PlannerDemoNote(
              label: 'The position, progress, and notifications above are '
                  'simulated. Real GPS tracking replaces them when the '
                  'tracking integration lands.',
            ),
          ],
        );
      },
    );
  }
}
