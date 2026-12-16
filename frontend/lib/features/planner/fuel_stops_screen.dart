import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_card.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../data/planner_service.dart';
import 'planner_ui.dart';
import 'trip_setup_screen.dart';

/// The planner's refuelling view.
///
/// With a built itinerary it lists every gas station along the planned drive,
/// in driving order, with each station's pump price. Without one it lists the
/// Admin's stations by price, so the surface still explains what refuelling
/// will cost before a route exists.
class FuelStopsScreen extends StatelessWidget {
  const FuelStopsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([PlannerStore.instance, AppStore.instance]),
      builder: (context, _) {
        final trip = PlannerStore.instance.selectedPlan;
        final itinerary = PlannerStore.instance.itinerary;
        final hasDraft = itinerary != null && itinerary.stops.isNotEmpty;
        final hasPlan = trip != null || hasDraft;
        final alongRoute = trip != null
            ? tripRouteFuelStops(trip)
            : hasDraft
                ? routeFuelStops(itinerary)
                : const [];
        final routeKm = trip?.totalDistanceKm ?? itinerary?.distanceKm ?? 0;
        final startName = trip?.start?.name ??
            itinerary?.startName ??
            PlannerStore.instance.preferences.startName;
        final alongIds = {
          for (final stop in alongRoute) stop.station.id,
        };
        final others = [
          for (final station in _catalogStations())
            if (!alongIds.contains(station.id)) station,
        ]..sort(_byPrice);

        return PlannerScaffold(
          title: 'Fuel stops',
          subtitle: hasPlan
              ? '${alongRoute.length} '
                  '${alongRoute.length == 1 ? 'station' : 'stations'} along '
                  'the ${km(routeKm)} route'
              : 'Gas stations in the catalog',
          actions: [
            IconButton(
              tooltip: 'Plan a trip',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TripSetupScreen(),
                ),
              ),
              icon: const Icon(Icons.route_rounded),
            ),
          ],
          children: [
            if (hasPlan) ...[
              if (alongRoute.isEmpty)
                const PlannerEmpty(
                  icon: Icons.local_gas_station_rounded,
                  title: 'No stations on this drive',
                  message:
                      'None of the catalog stations sit within a short detour '
                      'of the planned route. Add one in Admin with its pump '
                      'price.',
                )
              else
                PlannerSection(
                  title: 'Along the planned route',
                  caption:
                      'In driving order from $startName. '
                      'The backend keeps stations out of the stop list — '
                      'these are refuelling options, not destinations.',
                  child: Column(
                    children: [
                      for (final fuelStop in alongRoute)
                        Padding(
                          padding:
                              const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: FuelStopCard(fuelStop: fuelStop),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
            ],
            PlannerSection(
              title: hasPlan ? 'Elsewhere in the catalog' : 'All stations',
              caption: hasPlan
                  ? 'Stations outside the planned corridor, cheapest first.'
                  : 'Build an itinerary and the stations along that drive '
                      'appear here in driving order. Cheapest first for now.',
              child: others.isEmpty
                  ? const PlannerEmpty(
                      icon: Icons.local_gas_station_rounded,
                      title: 'No stations in the catalog',
                      message:
                          'Add gas stations in Admin — name, location, and '
                          'the pump price to compare.',
                      compact: true,
                    )
                  : Column(
                      children: [
                        for (final station in others)
                          Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: _CatalogStationCard(station: station),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const PlannerDemoNote(
              label:
                  'Pump prices are the per-station values the Admin sets — '
                  'dummy values for now, replaced whenever real prices land '
                  'in the database.',
            ),
          ],
        );
      },
    );
  }

  static List<Destination> _catalogStations() => [
        for (final destination in AppStore.instance.destinations)
          if (destination.isGasStation) destination,
      ];

  static int _byPrice(Destination a, Destination b) {
    final aPrice = AppStore.instance.stationSortPrice(a) ?? double.infinity;
    final bPrice = AppStore.instance.stationSortPrice(b) ?? double.infinity;
    return aPrice.compareTo(bPrice);
  }
}

/// A station with no route context yet: what it charges, not where it sits.
class _CatalogStationCard extends StatelessWidget {
  final Destination station;

  const _CatalogStationCard({required this.station});

  @override
  Widget build(BuildContext context) {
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
              color: context.appColors.textSecondary,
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
                  station.town.isEmpty ? 'District' : station.town,
                  style: context.text.captionMuted,
                ),
              ],
            ),
          ),
          AppBadge(
            label: price == null ? 'No price set' : '₱${price.toStringAsFixed(2)}/L',
            tone: price == null ? BadgeTone.neutral : BadgeTone.accent,
          ),
        ],
      ),
    );
  }
}
