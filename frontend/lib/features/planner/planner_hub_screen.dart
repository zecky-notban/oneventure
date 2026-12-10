import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_page_header.dart';
import '../../data/models.dart';
import '../../data/planner_service.dart';
import 'budget_screen.dart';
import 'dining_screen.dart';
import 'fuel_stops_screen.dart';
import 'history_screen.dart';
import 'itinerary_screen.dart';
import 'monitoring_screen.dart';
import 'planner_ui.dart';
import 'recommendations_screen.dart';
import 'settings_screen.dart';
import 'stays_screen.dart';
import 'trip_setup_screen.dart';

/// The planner tab: one draft, the backend's saved trips, and every planning
/// surface.
class PlannerHubScreen extends StatefulWidget {
  const PlannerHubScreen({super.key});

  @override
  State<PlannerHubScreen> createState() => _PlannerHubScreenState();
}

class _PlannerHubScreenState extends State<PlannerHubScreen> {
  final PlannerStore _store = PlannerStore.instance;
  int _savedIndex = 0;

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  void _newPlan() {
    _store.resetDraft(keepPreferences: false);
    _open(const TripSetupScreen());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final saved = _store.savedPlans;
        if (saved.isNotEmpty && _savedIndex >= saved.length) {
          _savedIndex = saved.length - 1;
        }
        final plan = saved.isEmpty ? null : saved[_savedIndex];
        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.lg,
              AppSpacing.screenH,
              AppSpacing.bottomNavClearance,
            ),
            children: [
              AppPageHeader(
                title: 'Trip Planner',
                subtitle:
                    'Recommendations, then the whole trip — fuel, '
                    'meals, rooms, and the return home',
                trailing: IconButton(
                  tooltip: 'Planner settings',
                  onPressed: () => _open(const PlannerSettingsScreen()),
                  icon: const Icon(Icons.tune_rounded),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (_store.hasPlan) ...[
                _DraftCard(
                  onItinerary: () => _open(const ItineraryScreen()),
                  onBudget: () => _open(const BudgetScreen()),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: 'Start a new plan',
                  icon: Icons.add_rounded,
                  variant: ButtonVariant.secondary,
                  onTap: _newPlan,
                ),
              ] else
                AppButton(
                  label: 'Plan a new trip',
                  icon: Icons.route_rounded,
                  onTap: _newPlan,
                ),
              const SizedBox(height: AppSpacing.lg),
              if (plan != null) ...[
                PlannerSection(
                  title: 'Upcoming trip',
                  actionLabel: 'History',
                  onAction: () => _open(const TripHistoryScreen()),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (saved.length > 1)
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.chevron_left_rounded),
                              onPressed: _savedIndex > 0
                                  ? () => setState(() => _savedIndex--)
                                  : null,
                            ),
                            Expanded(
                              child: Text(
                                'Plan ${_savedIndex + 1} of ${saved.length}',
                                textAlign: TextAlign.center,
                                style: AppType.caption,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.chevron_right_rounded),
                              onPressed: _savedIndex < saved.length - 1
                                  ? () => setState(() => _savedIndex++)
                                  : null,
                            ),
                          ],
                        ),
                      _SavedTripCard(trip: plan),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              PlannerSection(
                title: 'Planning tools',
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _HubTile(
                            icon: Icons.travel_explore_rounded,
                            title: 'Destinations',
                            subtitle: 'Your picks',
                            onTap: () => _open(
                              const RecommendationsScreen(pickedOnly: true),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _HubTile(
                            icon: Icons.route_rounded,
                            title: 'Itinerary',
                            subtitle: 'Day by day',
                            onTap: () => _open(const ItineraryScreen()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: _HubTile(
                            icon: Icons.payments_rounded,
                            title: 'Budget',
                            subtitle: 'Full breakdown',
                            onTap: () => _open(const BudgetScreen()),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _HubTile(
                            icon: Icons.bed_rounded,
                            title: 'Stays',
                            subtitle: 'Lodging costs',
                            onTap: () => _open(const StaysScreen()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: _HubTile(
                            icon: Icons.restaurant_rounded,
                            title: 'Dining',
                            subtitle: 'Meal prices',
                            onTap: () => _open(const DiningScreen()),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _HubTile(
                            icon: Icons.near_me_rounded,
                            title: 'Monitoring',
                            subtitle: 'Simulated live trip',
                            onTap: () => _open(const MonitoringScreen()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: _HubTile(
                            icon: Icons.local_gas_station_rounded,
                            title: 'Fuel stops',
                            subtitle: 'Stations on the route',
                            onTap: () => _open(const FuelStopsScreen()),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _HubTile(
                            icon: Icons.history_rounded,
                            title: 'History',
                            subtitle: 'Past trips saved on the server',
                            onTap: () => _open(const TripHistoryScreen()),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              const PlannerDemoNote(),
            ],
          ),
        );
      },
    );
  }
}

class _DraftCard extends StatelessWidget {
  final VoidCallback onItinerary;
  final VoidCallback onBudget;

  const _DraftCard({required this.onItinerary, required this.onBudget});

  @override
  Widget build(BuildContext context) {
    final store = PlannerStore.instance;
    final itinerary = store.itinerary!;
    final prefs = store.preferences;
    final over = store.budget.overBudget;
    final ceiling = prefs.hasBudgetRange
        ? '${peso(prefs.budgetMin)}–${peso(prefs.budget)}'
        : peso(prefs.budget);
    return AppCard(
      borderColor: AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppBadge(label: 'Draft', tone: BadgeTone.accent),
              const Spacer(),
              Text(
                planDate(prefs.startDate),
                style: AppType.caption,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${itinerary.days.length}-day plan · '
            '${itinerary.stops.length} destinations',
            style: AppType.bodyStrong,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${km(itinerary.distanceKm)} · '
            '${minutes(itinerary.travelTimeMin)} · '
            '${litres(itinerary.fuelLitres)} fuel',
            style: AppType.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          PlannerProgress(
            value: store.budget.utilisation,
            color: over ? AppColors.coral : AppColors.primary,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${peso(store.budget.total)} of $ceiling · '
            '${over ? 'over budget' : 'within budget'}',
            style: AppType.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Itinerary',
                  icon: Icons.route_rounded,
                  onTap: onItinerary,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: 'Budget',
                  icon: Icons.payments_rounded,
                  variant: ButtonVariant.secondary,
                  onTap: onBudget,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SavedTripCard extends StatelessWidget {
  final Trip trip;

  const _SavedTripCard({required this.trip});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ItineraryScreen()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(trip.name, style: AppType.bodyStrong),
              ),
              AppBadge(
                label: trip.status.label,
                tone: trip.status == TripStatus.completed
                    ? BadgeTone.success
                    : BadgeTone.accent,
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${planDate(trip.createdAt)} · '
            '${trip.stops.length} destinations · '
            '${km(trip.totalDistanceKm)}',
            style: AppType.caption,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text('Fuel cost', style: AppType.captionMuted),
              const Spacer(),
              Text(
                peso(trip.expense),
                style: AppType.bodyStrong.copyWith(
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HubTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _HubTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.primary),
          const SizedBox(height: AppSpacing.sm),
          Text(title, style: AppType.bodyStrong),
          Text(subtitle, style: AppType.captionMuted, maxLines: 1),
        ],
      ),
    );
  }
}
