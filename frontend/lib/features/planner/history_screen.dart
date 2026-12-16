import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_card.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import 'planner_ui.dart';

/// The trips saved on the backend.
class TripHistoryScreen extends StatelessWidget {
  const TripHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final plans = store.trips;
        return PlannerScaffold(
          title: 'Trip history',
          subtitle: '${plans.length} saved '
              '${plans.length == 1 ? 'trip' : 'trips'}',
          children: [
            if (plans.isEmpty)
              const PlannerEmpty(
                icon: Icons.history_rounded,
                title: 'No trips yet',
                message: 'A trip you save from the budget screen appears here '
                    'with the server\'s estimate.',
              )
            else
              for (final plan in plans) ...[
                _HistoryCard(plan: plan),
                const SizedBox(height: AppSpacing.md),
              ],
            const SizedBox(height: AppSpacing.sm),
            const PlannerDemoNote(),
          ],
        );
      },
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final Trip plan;

  const _HistoryCard({required this.plan});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.name,
                  maxLines: 2,
                  style: context.text.bodyStrong,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppBadge(
                label: plan.status.label,
                tone: plan.status == TripStatus.completed
                    ? BadgeTone.success
                    : plan.status == TripStatus.cancelled
                        ? BadgeTone.neutral
                        : BadgeTone.accent,
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${planDate(plan.createdAt)} · '
            '${plan.stops.length} destinations · '
            '${km(plan.totalDistanceKm)}',
            style: context.text.captionMuted,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text(minutes(plan.travelTimeMin), style: context.text.caption),
              const SizedBox(width: AppSpacing.md),
              Text(litres(plan.predictedFuelL), style: context.text.caption),
              const Spacer(),
              Text(
                peso(plan.expense),
                style: context.text.bodyStrong.copyWith(
                  color: context.appColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Fuel cost snapshot for ${plan.vehicle.type} · '
            '${plan.fuelType.label}',
            style: context.text.captionMuted,
          ),
        ],
      ),
    );
  }
}
