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

/// The planner tab: one selected trip, and every planning tool for it.
class PlannerHubScreen extends StatefulWidget {
  const PlannerHubScreen({super.key});

  @override
  State<PlannerHubScreen> createState() => _PlannerHubScreenState();
}

class _PlannerHubScreenState extends State<PlannerHubScreen> {
  final PlannerStore _store = PlannerStore.instance;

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
        final selected = _store.selectedPlan;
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
              if (saved.isNotEmpty) ...[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SELECTED TRIP', style: AppType.overline),
                      const SizedBox(height: AppSpacing.xs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceAlt.withValues(alpha: 0.55),
                          borderRadius: AppRadius.allMd,
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: selected?.id,
                            isExpanded: true,
                            borderRadius: AppRadius.allMd,
                            icon: const Icon(Icons.expand_more_rounded),
                            items: [
                              for (final trip in saved)
                                DropdownMenuItem<String>(
                                  value: trip.id,
                                  child: Text(
                                    '${trip.name} · ${trip.status.label}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (id) {
                              if (id == null) return;
                              for (final trip in saved) {
                                if (trip.id == id) {
                                  _store.selectPlan(trip);
                                  return;
                                }
                              }
                            },
                          ),
                        ),
                      ),
                      if (selected != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _TripSummary(trip: selected),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (selected != null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Mark as done',
                          icon: Icons.check_circle_outline_rounded,
                          variant: ButtonVariant.secondary,
                          onTap: () => markTripDone(context, selected),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: AppButton(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          variant: ButtonVariant.secondary,
                          onTap: () => deleteSavedTrip(context, selected),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                const SizedBox(height: AppSpacing.lg),
              ],
              PlannerSection(
                title: 'Planning tools',
                caption: selected == null
                    ? 'Plan a trip, then use these tools.'
                    : 'For ${selected.name}.',
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _HubTile(
                            icon: Icons.travel_explore_rounded,
                            title: 'Destinations',
                            subtitle: selected == null
                                ? 'Your picks'
                                : 'Stops in the trip',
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
                            subtitle: 'Stops in order',
                            onTap: () => _open(
                              ItineraryScreen(showSavedTrip: selected != null),
                            ),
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
                            subtitle: 'Trip cost',
                            onTap: () => _open(
                              BudgetScreen(showSavedTrip: selected != null),
                            ),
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

/// Facts of the trip the dropdown selected.
class _TripSummary extends StatelessWidget {
  final Trip trip;

  const _TripSummary({required this.trip});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt.withValues(alpha: 0.55),
        borderRadius: AppRadius.allMd,
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppBadge(
                label: trip.status.label,
                tone: trip.status == TripStatus.completed
                    ? BadgeTone.success
                    : BadgeTone.accent,
              ),
              const Spacer(),
              Text(planDate(trip.createdAt), style: AppType.caption),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${trip.stops.length} destinations · '
            '${km(trip.totalDistanceKm)} · '
            '${minutes(trip.travelTimeMin)}',
            style: AppType.body,
          ),
          const SizedBox(height: AppSpacing.xs),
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
