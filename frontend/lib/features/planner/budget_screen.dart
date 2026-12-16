import 'package:flutter/material.dart';

import '../../core/app_nav.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../data/api_client.dart';
import '../../data/itinerary_models.dart';
import '../../data/models.dart';
import '../../data/planner_models.dart';
import '../../data/planner_service.dart';
import 'itinerary_screen.dart';
import 'planner_ui.dart';

/// The backend's complete cost of the trip: fuel, meals, rooms, and fees.
class BudgetScreen extends StatefulWidget {
  /// Shows the cost recorded with the trip selected in the Planner.
  final bool showSavedTrip;

  const BudgetScreen({super.key, this.showSavedTrip = false});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  final PlannerStore _store = PlannerStore.instance;
  bool _saving = false;

  Future<void> _buildItinerary() async {
    await _store.generate();
    if (!mounted || _store.hasPlan) return;
    showAppSnack(
      context,
      _store.error ?? 'Select destinations before building the trip.',
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final plan = await _store.savePlan();
      if (!mounted) return;
      if (plan == null) {
        showAppSnack(context, 'Nothing to save yet.');
        return;
      }
      // Saved: say where it landed, then leave the planning flow. The
      // Planner tab's trip dropdown shows the saved trip the moment this
      // lands there, because the trip now lives on the backend.
      showAppSnack(
        context,
        'Saved "${plan.name}" — it is now the selected trip in the Planner.',
      );
      Navigator.of(context).popUntil((route) => route.isFirst);
      AppNav.instance.go(AppNav.planner);
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
        final budget = _store.budget;
        if (itinerary == null || itinerary.stops.isEmpty || budget.isEmpty) {
          return PlannerScaffold(
            title: 'Budget breakdown',
            children: [
              PlannerEmpty(
                icon: Icons.payments_rounded,
                title: 'No budget yet',
                message:
                    'Build the itinerary first, then every planned cost '
                    'appears here — fuel, meals, rooms, fees, and the return '
                    'journey.',
                action: AppButton(
                  label: 'Build the itinerary',
                  icon: Icons.auto_awesome_rounded,
                  busy: _store.generating,
                  onTap: _buildItinerary,
                ),
              ),
            ],
          );
        }

        final prefs = _store.preferences;
        final over = budget.overBudget;
        return PlannerScaffold(
          title: 'Budget breakdown',
          subtitle: '${budget.travelers} travelers · ${budget.days} days',
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('TOTAL PLANNED COST', style: context.text.overline),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          peso(budget.total),
                          style: context.text.numeric.copyWith(
                            color: over ? context.appColors.coral : context.appColors.primary,
                          ),
                        ),
                      ),
                      Text(
                        prefs.hasBudgetRange
                            ? 'of ${peso(prefs.budgetMin)}–'
                                  '${peso(budget.budget)}'
                            : 'of ${peso(budget.budget)}',
                        style: context.text.label,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  PlannerProgress(
                    value: budget.utilisation,
                    color: over ? context.appColors.coral : context.appColors.primary,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          over
                              ? '${peso(budget.remaining.abs())} over budget'
                              : '${peso(budget.remaining)} left in the '
                                    'budget',
                          style: context.text.bodyStrong.copyWith(
                            color: over ? context.appColors.coral : context.appColors.green,
                          ),
                        ),
                      ),
                      Text(
                        '${(budget.utilisation * 100).round()}% used',
                        style: context.text.caption,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: PlannerStat(
                          label: 'Per traveler',
                          value: peso(budget.perTraveler),
                        ),
                      ),
                      Expanded(
                        child: PlannerStat(
                          label: 'Per day',
                          value: peso(budget.perDay),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            PlannerSection(
              title: 'Where the money goes',
              caption: 'Every leg counts: the drive home is included in fuel.',
              child: AppCard(
                child: Column(
                  children: [
                    for (var i = 0; i < budget.lines.length; i++) ...[
                      _LineRow(line: budget.lines[i], total: budget.total),
                      if (i < budget.lines.length - 1)
                        const Divider(height: AppSpacing.xl),
                    ],
                  ],
                ),
              ),
            ),
            if (itinerary.fuelPrice != null) ...[
              const SizedBox(height: AppSpacing.lg),
              PlannerSection(
                title: 'Where the fuel price came from',
                caption:
                    'Pump prices differ by municipality, so the plan is priced '
                    'at a station on the drive when one is published there.',
                child: _FuelPriceCard(price: itinerary.fuelPrice!),
              ),
            ],
            if (itinerary.warnings.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              PlannerSection(
                title: 'Before you go',
                child: Column(
                  children: [
                    for (final warning in itinerary.warnings)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: AppCard(
                          color: context.appColors.surfaceAlt,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: context.appColors.amber,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(warning, style: context.text.caption),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                AppBadge(
                  label: itinerary.method,
                  tone: itinerary.usedFallback
                      ? BadgeTone.warning
                      : BadgeTone.success,
                  icon: itinerary.usedFallback
                      ? Icons.science_rounded
                      : Icons.account_tree_rounded,
                ),
                if (itinerary.modelVersion != null)
                  AppBadge(label: 'model ${itinerary.modelVersion}'),
                if (itinerary.planMethod.isNotEmpty)
                  AppBadge(
                    label: itinerary.planMethod,
                    tone: itinerary.builtWithDecisionTree
                        ? BadgeTone.success
                        : BadgeTone.warning,
                    icon: Icons.route_rounded,
                  ),
              ],
            ),
            if (itinerary.planSelectedReason.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(itinerary.planSelectedReason, style: context.text.captionMuted),
            ],
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'View the itinerary',
              icon: Icons.route_rounded,
              variant: ButtonVariant.secondary,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ItineraryScreen(),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: _saving ? 'Saving…' : 'Save this plan',
              icon: Icons.bookmark_add_rounded,
              busy: _saving,
              onTap: _saving ? null : _save,
            ),
            const SizedBox(height: AppSpacing.lg),
            const PlannerDemoNote(),
          ],
        );
      },
    );
  }

  /// The saved trip's cost. Fuel is the recorded figure; food and transient
  /// (lodging) are estimated from the catalog rates.
  Widget _savedTripView(Trip trip) {
    final cost = estimateSavedTripCost(
      trip,
      travelers: _store.preferences.travelers,
      fallbackDays: _store.preferences.days,
    );
    final lines = <BudgetLine>[
      BudgetLine(
        label: 'Fuel (recorded)',
        amount: trip.expense,
        note:
            '${litres(trip.predictedFuelL)} at '
            '₱${trip.fuelPricePerLitre.toStringAsFixed(2)}/L',
      ),
      BudgetLine(
        label: 'Food (estimated)',
        amount: cost.food,
        note:
            '${cost.travelers} '
            '${cost.travelers == 1 ? 'traveler' : 'travelers'} · '
            '${cost.days} ${cost.days == 1 ? 'day' : 'days'}',
      ),
      if (cost.transient > 0)
        BudgetLine(
          label: 'Transient (estimated)',
          amount: cost.transient,
          note:
              '${cost.nights} ${cost.nights == 1 ? 'night' : 'nights'} · '
              '${peso(cost.nightly)}/night'
              '${cost.usesDefaultRate ? ' default' : ' catalog'} rate',
        ),
    ];
    final total = lines.fold<double>(0, (sum, line) => sum + line.amount);
    return PlannerScaffold(
      title: 'Saved trip cost',
      subtitle: trip.name,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ESTIMATED TRIP COST', style: context.text.overline),
              const SizedBox(height: AppSpacing.xs),
              Text(
                peso(total),
                style: context.text.numeric.copyWith(color: context.appColors.primary),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Fuel is the saved cost. Food and transient are estimates from '
                'the catalog rates.',
                style: context.text.caption,
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: PlannerStat(
                      label: 'Per traveler',
                      value: peso(total / cost.travelers),
                    ),
                  ),
                  Expanded(
                    child: PlannerStat(
                      label: 'Per day',
                      value: peso(total / cost.days),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'Where the money goes',
          caption: 'Recorded fuel plus the estimated food and transient cost.',
          child: AppCard(
            child: Column(
              children: [
                for (var i = 0; i < lines.length; i++) ...[
                  _LineRow(line: lines[i], total: total),
                  if (i < lines.length - 1)
                    const Divider(height: AppSpacing.xl),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'Trip facts',
          child: AppCard(
            child: Column(
              children: [
                _SavedFact(label: 'Vehicle', value: trip.vehicle.type),
                const Divider(height: AppSpacing.xl),
                _SavedFact(label: 'Fuel type', value: trip.fuelType.label),
                const Divider(height: AppSpacing.xl),
                _SavedFact(
                  label: 'Travel time',
                  value: minutes(trip.travelTimeMin),
                ),
                const Divider(height: AppSpacing.xl),
                _SavedFact(label: 'Stops', value: '${trip.stops.length}'),
                if (trip.start != null) ...[
                  const Divider(height: AppSpacing.xl),
                  _SavedFact(label: 'Start', value: trip.start!.name),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppCard(
          color: context.appColors.surfaceAlt,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: context.appColors.amber,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'A saved trip records its fuel cost. The food cost uses the '
                  'meal rates of its food stops and the daily meal allowance. '
                  'The transient cost uses the cheapest nightly rate of its '
                  'lodging stops, or the default nightly rate. Both estimates '
                  'use the traveler count in the Planner settings.',
                  style: context.text.caption,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const PlannerDemoNote(),
      ],
    );
  }
}

/// One labelled fact of a saved trip.
class _SavedFact extends StatelessWidget {
  final String label;
  final String value;

  const _SavedFact({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: context.text.captionMuted)),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: context.text.bodyStrong,
          ),
        ),
      ],
    );
  }
}

class _LineRow extends StatelessWidget {
  final BudgetLine line;
  final double total;

  const _LineRow({required this.line, required this.total});

  @override
  Widget build(BuildContext context) {
    final share = total <= 0 ? 0.0 : line.amount / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(line.label, style: context.text.bodyStrong)),
            Text(peso(line.amount), style: context.text.bodyStrong),
          ],
        ),
        if (line.note != null) ...[
          const SizedBox(height: 2),
          Text(line.note!, style: context.text.captionMuted),
        ],
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(child: PlannerProgress(value: share)),
            const SizedBox(width: AppSpacing.sm),
            SizedBox(
              width: 40,
              child: Text(
                '${(share * 100).round()}%',
                textAlign: TextAlign.end,
                style: context.text.caption,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Explains the per-litre figure behind the fuel line: the station on the
/// planned drive that set it, the prices it was compared against, and the
/// district price it replaces.
class _FuelPriceCard extends StatelessWidget {
  final ItineraryFuelPrice price;

  const _FuelPriceCard({required this.price});

  @override
  Widget build(BuildContext context) {
    final station = price.usedStation;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: context.appColors.surfaceAlt,
                  borderRadius: AppRadius.allMd,
                ),
                child: Icon(
                  station
                      ? Icons.local_gas_station_rounded
                      : Icons.public_rounded,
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
                      station
                          ? (price.stationName ?? 'Station on the route')
                          : 'District-wide price',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      station
                          ? '${price.stationTown?.isEmpty ?? true ? 'On the route' : price.stationTown}'
                                ' · ₱${price.pricePerLitre.toStringAsFixed(2)}/L'
                          : 'No priced station sits on this drive · '
                                '₱${price.pricePerLitre.toStringAsFixed(2)}/L',
                      style: context.text.captionMuted,
                    ),
                  ],
                ),
              ),
              AppBadge(
                label: station ? 'Route station' : 'District price',
                tone: station ? BadgeTone.success : BadgeTone.warning,
              ),
            ],
          ),
          if (station && price.stationsConsidered > 1) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Compared ${price.stationsConsidered} stations along the drive: '
              '₱${price.corridorMin?.toStringAsFixed(2) ?? '—'}–'
              '₱${price.corridorMax?.toStringAsFixed(2) ?? '—'}/L'
              '${price.corridorAverage == null ? '' : ', averaging ₱${price.corridorAverage!.toStringAsFixed(2)}/L'}.',
              style: context.text.captionMuted,
            ),
          ],
          if (station && price.districtPrice > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'The district table lists '
              '₱${price.districtPrice.toStringAsFixed(2)}/L; this plan uses the '
              'station instead.',
              style: context.text.captionMuted,
            ),
          ],
        ],
      ),
    );
  }
}
