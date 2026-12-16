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

/// Overnight costs for the trip's nights.
///
/// Lodging is a backend cost: the itinerary reports the nightly allowance and
/// the Admin can set a per-destination rate. This screen explains both.
class StaysScreen extends StatefulWidget {
  const StaysScreen({super.key});

  @override
  State<StaysScreen> createState() => _StaysScreenState();
}

class _StaysScreenState extends State<StaysScreen> {
  final PlannerStore _store = PlannerStore.instance;

  @override
  void initState() {
    super.initState();
    if (_store.defaults.isEmpty) _store.loadDefaults();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_store, AppStore.instance]),
      builder: (context, _) {
        final prefs = _store.preferences;
        final nights = prefs.nights == 0 ? 1 : prefs.nights;
        final fallback =
            (_store.defaults['lodging_per_night_php'] as num?)?.toDouble();
        final lodging = AppStore.instance.destinations
            .where(_isLodging)
            .toList()
          ..sort((a, b) {
            final aRate = a.lodgingCostPerNightPhp ?? double.infinity;
            final bRate = b.lodgingCostPerNightPhp ?? double.infinity;
            return aRate.compareTo(bRate);
          });
        final itinerary = _store.itinerary;
        final trip = _store.selectedPlan;
        final tripStays = [
          for (final destination in trip?.destinations ?? const <Destination>[])
            if (_isLodging(destination)) destination,
        ];
        final overnightDays = itinerary == null || trip != null
            ? const <String>[]
            : [
                for (final day in itinerary.days)
                  if (!day.returnsHome && day.overnightTown != null)
                    'Day ${day.day} · ${day.overnightTown} · '
                        '${peso(day.overnightCost)}',
              ];

        return PlannerScaffold(
          title: 'Where to stay',
          subtitle: trip != null
              ? 'Rates for ${trip.name}'
              : '${prefs.travelers} travelers · '
                  '${prefs.nights} ${prefs.nights == 1 ? 'night' : 'nights'}',
          children: [
            AppCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.bed_rounded,
                      size: 18, color: context.appColors.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      fallback == null
                          ? 'The backend budgets a nightly lodging allowance '
                              'for trips longer than one day.'
                          : 'The backend budgets ${peso(fallback)} per night '
                              'unless the Admin sets a destination rate.',
                      style: context.text.caption,
                    ),
                  ),
                ],
              ),
            ),
            if (overnightDays.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              PlannerSection(
                title: 'In the current plan',
                child: Column(
                  children: [
                    for (final line in overnightDays)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: AppCard(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            children: [
                              Icon(Icons.nightlight_round,
                                  size: 16, color: context.appColors.primary),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(line, style: context.text.body),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (tripStays.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              PlannerSection(
                title: 'Lodging in the selected trip',
                caption: 'Stops saved with the trip in the Planner.',
                child: Column(
                  children: [
                    for (final stay in tripStays) ...[
                      _StayCard(
                        stay: stay,
                        nights: nights,
                        fallback: fallback,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            PlannerSection(
              title: 'Lodging in the catalog',
              caption: 'Rates are maintained by the Admin.',
              child: lodging.isEmpty
                  ? PlannerEmpty(
                      icon: Icons.bed_rounded,
                      title: 'No lodging listed',
                      message: 'Add a hotel, transient, or resort in Admin and '
                          'set its nightly rate to price a night.',
                      action: AppButton(
                        label: 'Reload',
                        icon: Icons.refresh_rounded,
                        variant: ButtonVariant.secondary,
                        onTap: () => AppStore.instance.syncWithServer(),
                      ),
                    )
                  : Column(
                      children: [
                        for (final stay in lodging) ...[
                          _StayCard(
                            stay: stay,
                            nights: nights,
                            fallback: fallback,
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

  static bool _isLodging(Destination destination) {
    final category = destination.category.toLowerCase();
    return destination.lodgingCostPerNightPhp != null ||
        category.contains('hotel') ||
        category.contains('resort') ||
        category.contains('lodging') ||
        category.contains('transient') ||
        category.contains('inn') ||
        category.contains('hostel');
  }
}

class _StayCard extends StatelessWidget {
  final Destination stay;
  final int nights;
  final double? fallback;

  const _StayCard({
    required this.stay,
    required this.nights,
    required this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    final rate = stay.lodgingCostPerNightPhp ?? fallback;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stay.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    Text(
                      '${stay.category} · ${stay.town}',
                      style: context.text.captionMuted,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    rate == null ? '—' : peso(rate),
                    style: context.text.heading,
                  ),
                  Text('per night', style: context.text.captionMuted),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              AppBadge(
                label: '$nights ${nights == 1 ? 'night' : 'nights'}',
                tone: BadgeTone.accent,
              ),
              AppBadge(
                label: '${stay.rating.toStringAsFixed(1)} ★',
                tone: BadgeTone.warning,
              ),
              if (stay.lodgingCostPerNightPhp == null)
                const AppBadge(
                  label: 'Using default rate',
                  tone: BadgeTone.neutral,
                ),
            ],
          ),
          if (rate != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Estimated total: ${peso(rate * nights)}',
              style: context.text.bodyStrong.copyWith(color: context.appColors.primary),
            ),
          ],
        ],
      ),
    );
  }
}
