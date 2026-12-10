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
import '../../data/planner_models.dart';
import '../../data/planner_service.dart';
import 'itinerary_screen.dart';
import 'planner_ui.dart';

/// The backend's complete cost of the trip: fuel, meals, rooms, and fees.
class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key});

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
      // Planner tab's "Upcoming trip" section shows the saved trip the moment
      // this lands there, because the trip now lives on the backend.
      showAppSnack(
        context,
        'Saved "${plan.name}" — see it under Upcoming trip on the Planner.',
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
        final itinerary = _store.itinerary;
        final budget = _store.budget;
        if (itinerary == null || itinerary.stops.isEmpty || budget.isEmpty) {
          return PlannerScaffold(
            title: 'Budget breakdown',
            children: [
              PlannerEmpty(
                icon: Icons.payments_rounded,
                title: 'No budget yet',
                message: 'Build the itinerary first, then every planned cost '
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
                  Text('TOTAL PLANNED COST', style: AppType.overline),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          peso(budget.total),
                          style: AppType.numeric.copyWith(
                            color: over ? AppColors.coral : AppColors.primary,
                          ),
                        ),
                      ),
                      Text(
                        prefs.hasBudgetRange
                            ? 'of ${peso(prefs.budgetMin)}–'
                                '${peso(budget.budget)}'
                            : 'of ${peso(budget.budget)}',
                        style: AppType.label,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  PlannerProgress(
                    value: budget.utilisation,
                    color: over ? AppColors.coral : AppColors.primary,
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
                          style: AppType.bodyStrong.copyWith(
                            color: over ? AppColors.coral : AppColors.green,
                          ),
                        ),
                      ),
                      Text(
                        '${(budget.utilisation * 100).round()}% used',
                        style: AppType.caption,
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
                      _LineRow(
                        line: budget.lines[i],
                        total: budget.total,
                      ),
                      if (i < budget.lines.length - 1)
                        const Divider(height: AppSpacing.xl),
                    ],
                  ],
                ),
              ),
            ),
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
                          color: AppColors.surfaceAlt,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: AppColors.amber,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(warning, style: AppType.caption),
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
              ],
            ),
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
            Expanded(child: Text(line.label, style: AppType.bodyStrong)),
            Text(peso(line.amount), style: AppType.bodyStrong),
          ],
        ),
        if (line.note != null) ...[
          const SizedBox(height: 2),
          Text(line.note!, style: AppType.captionMuted),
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
                style: AppType.caption,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
