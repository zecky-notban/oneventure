import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../data/planner_service.dart';
import 'planner_ui.dart';

/// Defaults and notifications for the planner.
class PlannerSettingsScreen extends StatefulWidget {
  const PlannerSettingsScreen({super.key});

  @override
  State<PlannerSettingsScreen> createState() => _PlannerSettingsScreenState();
}

class _PlannerSettingsScreenState extends State<PlannerSettingsScreen> {
  final PlannerStore _store = PlannerStore.instance;

  late RangeValues _budget;
  late int _travelers;
  late int _days;
  late String _vehicleId;
  bool _tripNotifications = true;

  @override
  void initState() {
    super.initState();
    final prefs = _store.preferences;
    final vehicles = AppStore.instance.vehicles;
    _travelers = prefs.travelers;
    _days = prefs.days;
    _vehicleId = prefs.vehicleId.isEmpty && vehicles.isNotEmpty
        ? vehicles.first.id
        : prefs.vehicleId;
    _budget = budgetRangeFor(prefs);
  }

  void _save() {
    _store.updatePreferences(_store.preferences.copyWith(
      travelers: _travelers,
      days: _days,
      vehicleId: _vehicleId,
      budget: _budget.end,
      budgetMin: _budget.start,
    ));
    showAppSnack(context, 'Planner defaults saved.');
  }

  Future<void> _resetDraft() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Reset the draft plan?',
      message: 'The unsaved itinerary, its budget, and the candidates are '
          'discarded. Saved trips are kept on the server.',
      confirmLabel: 'Reset draft',
      destructive: true,
      icon: Icons.restart_alt_rounded,
    );
    if (!confirmed || !mounted) return;
    _store.resetDraft();
    showAppSnack(context, 'Draft plan cleared.');
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = AppStore.instance.vehicles;
    final selected = AppStore.instance.vehicleById(_vehicleId);
    final fuelPrices = AppStore.instance.fuelPrices;
    return PlannerScaffold(
      title: 'Planner settings',
      bottomBar: AppButton(
        label: 'Save defaults',
        icon: Icons.check_rounded,
        onTap: _save,
      ),
      children: [
        PlannerSection(
          title: 'Default party',
          caption: 'Used each time a new plan starts.',
          child: AppCard(
            child: Column(
              children: [
                PlannerCounter(
                  label: 'Travelers',
                  value: _travelers,
                  min: 1,
                  max: 12,
                  onChanged: (value) => setState(() => _travelers = value),
                ),
                const Divider(height: AppSpacing.xl),
                PlannerCounter(
                  label: 'Travel days',
                  value: _days,
                  helper: 'A 3-day trip sleeps two nights',
                  min: 1,
                  max: 6,
                  onChanged: (value) => setState(() => _days = value),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'Default budget range',
          caption: 'Only destinations whose whole trip fits under the top of '
              'the range are proposed.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: PlannerStat(
                      label: 'At least',
                      value: peso(_budget.start),
                    ),
                  ),
                  Expanded(
                    child: PlannerStat(
                      label: 'At most',
                      value: peso(_budget.end),
                    ),
                  ),
                ],
              ),
              RangeSlider(
                values: _budget,
                min: budgetSliderMin,
                max: budgetSliderMax,
                divisions:
                    ((budgetSliderMax - budgetSliderMin) / budgetSliderStep)
                        .round(),
                labels: RangeLabels(peso(_budget.start), peso(_budget.end)),
                onChanged: (values) => setState(() => _budget = values),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'Default vehicle',
          caption: selected == null
              ? 'Add a vehicle in Admin to plan a trip.'
              : '${selected.ratedKmPerLitre.toStringAsFixed(1)} km/L · '
                  '${selected.fuelType.label}',
          child: vehicles.isEmpty
              ? AppCard(
                  child: Text(
                    'No vehicles are in the catalog yet.',
                    style: context.text.caption,
                  ),
                )
              : Column(
                  children: [
                    for (final item in vehicles)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: AppCard(
                          onTap: () => setState(() => _vehicleId = item.id),
                          borderColor: _vehicleId == item.id
                              ? context.appColors.primary
                              : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.md,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(item.type,
                                    style: context.text.bodyStrong),
                              ),
                              Text(
                                '${item.ratedKmPerLitre.toStringAsFixed(1)} km/L',
                                style: context.text.caption,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Icon(
                                _vehicleId == item.id
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color: _vehicleId == item.id
                                    ? context.appColors.primary
                                    : context.appColors.textFaint,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'Notifications',
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  value: _tripNotifications,
                  onChanged: (value) =>
                      setState(() => _tripNotifications = value),
                  title: const Text('Travel notifications'),
                  subtitle: const Text(
                    'Approaching stops, meal breaks, and the return home',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'Current fuel prices',
          caption: 'Maintained by the Admin and used by the server estimate.',
          child: AppCard(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: PlannerStat(
                        label: 'Gasoline',
                        value: fuelPrices.isEmpty
                            ? '—'
                            : '${peso(AppStore.instance.fuelPriceFor(FuelType.gasoline).pricePerLitre)} / L',
                      ),
                    ),
                    Expanded(
                      child: PlannerStat(
                        label: 'Diesel',
                        value: fuelPrices.isEmpty
                            ? '—'
                            : '${peso(AppStore.instance.fuelPriceFor(FuelType.diesel).pricePerLitre)} / L',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          label: 'Reset the draft plan',
          icon: Icons.restart_alt_rounded,
          variant: ButtonVariant.destructive,
          onTap: _resetDraft,
        ),
        const SizedBox(height: AppSpacing.lg),
        const PlannerDemoNote(),
      ],
    );
  }
}
