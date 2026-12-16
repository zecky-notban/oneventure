import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../data/planner_service.dart';
import 'planner_ui.dart';

/// Meal costs planned for the trip, priced per traveler.
///
/// The backend prices meals from the Admin's destination rates plus a labelled
/// per-day allowance. This screen explains the food rows in the catalog.
class DiningScreen extends StatefulWidget {
  const DiningScreen({super.key});

  @override
  State<DiningScreen> createState() => _DiningScreenState();
}

class _DiningScreenState extends State<DiningScreen> {
  final PlannerStore _store = PlannerStore.instance;

  @override
  void initState() {
    super.initState();
    if (_store.defaults.isEmpty) _store.loadDefaults();
  }

  double? _defaultMealCost(String category) {
    final table = _store.defaults['meal_cost_php'];
    if (table is Map) {
      final value = table[category];
      if (value is num) return value.toDouble();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_store, AppStore.instance]),
      builder: (context, _) {
        final prefs = _store.preferences;
        final itinerary = _store.itinerary;
        final trip = _store.selectedPlan;
        final tripFood = [
          for (final destination in trip?.destinations ?? const <Destination>[])
            if (destination.isRestaurant) destination,
        ];
        final eateries = AppStore.instance.destinations
            .where((d) => d.isRestaurant)
            .toList()
          ..sort((a, b) {
            final aCost = a.avgMealCostPhp ?? double.infinity;
            final bCost = b.avgMealCostPhp ?? double.infinity;
            return aCost.compareTo(bCost);
          });
        final allowance =
            (_store.defaults['meal_per_day_per_traveler_php'] as num?)
                ?.toDouble();

        return PlannerScaffold(
          title: 'Where to eat',
          subtitle: trip != null
              ? 'Rates for ${trip.name}'
              : '${prefs.travelers} travelers · prices per person',
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('MEAL BUDGET', style: context.text.overline),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    trip != null
                        ? 'Not stored with a saved trip'
                        : itinerary == null
                            ? 'Build an itinerary to price the trip\'s meals.'
                            : '${peso(itinerary.mealCost)} for the whole trip',
                    style: context.text.title,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    trip != null
                        ? 'Meals are priced while you plan. The rates below '
                            'are catalog prices, per person.'
                        : allowance == null
                            ? 'The backend uses a labelled per-day meal '
                                'allowance plus the food stops on the route.'
                            : 'At least ${peso(allowance)} per traveler per '
                                'day, plus the food stops on the route.',
                    style: context.text.caption,
                  ),
                ],
              ),
            ),
            if (tripFood.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              PlannerSection(
                title: 'Food stops in the selected trip',
                caption: 'Stops saved with the trip in the Planner.',
                child: Column(
                  children: [
                    for (final eatery in tripFood) ...[
                      _EateryCard(
                        eatery: eatery,
                        travelers: prefs.travelers,
                        fallback: _defaultMealCost(eatery.category),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            PlannerSection(
              title: 'Food spots in the catalog',
              caption: 'Rates are maintained by the Admin.',
              child: eateries.isEmpty
                  ? PlannerEmpty(
                      icon: Icons.restaurant_rounded,
                      title: 'No restaurants listed',
                      message: 'Add a restaurant or cafe in Admin and set its '
                          'average meal cost to price a meal.',
                      action: AppButton(
                        label: 'Reload',
                        icon: Icons.refresh_rounded,
                        variant: ButtonVariant.secondary,
                        onTap: () => AppStore.instance.syncWithServer(),
                      ),
                    )
                  : Column(
                      children: [
                        for (final eatery in eateries) ...[
                          _EateryCard(
                            eatery: eatery,
                            travelers: prefs.travelers,
                            fallback: _defaultMealCost(eatery.category),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const PlannerDemoNote(),
          ],
        );
      },
    );
  }
}

class _EateryCard extends StatelessWidget {
  final Destination eatery;
  final int travelers;
  final double? fallback;

  const _EateryCard({
    required this.eatery,
    required this.travelers,
    required this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    final cost = eatery.avgMealCostPhp ?? fallback;
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: context.appColors.surfaceAlt,
              borderRadius: AppRadius.allMd,
            ),
            child: Icon(
              eatery.category.toLowerCase().contains('cafe')
                  ? Icons.local_cafe_rounded
                  : Icons.restaurant_rounded,
              size: 18,
              color: context.appColors.coral,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eatery.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodyStrong,
                ),
                Text(
                  '${eatery.category} · ${eatery.town}'
                  '${eatery.openingHours == null ? '' : ' · ${eatery.openingHours}'}',
                  maxLines: 2,
                  style: context.text.captionMuted,
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    AppBadge(
                      label: cost == null
                          ? 'No meal rate'
                          : '${peso(cost)} per person',
                      tone: BadgeTone.food,
                    ),
                    if (cost != null)
                      AppBadge(
                        label: '${peso(cost * travelers)} for the party',
                      ),
                    AppBadge(
                      label: '${eatery.rating.toStringAsFixed(1)} ★',
                      tone: BadgeTone.warning,
                    ),
                    if (eatery.avgMealCostPhp == null && fallback != null)
                      const AppBadge(
                        label: 'Using default rate',
                        tone: BadgeTone.neutral,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
