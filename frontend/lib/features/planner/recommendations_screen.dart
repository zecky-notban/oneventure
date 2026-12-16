import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../data/itinerary_models.dart';
import '../../data/models.dart';
import '../../data/planner_service.dart';
import 'itinerary_screen.dart';
import 'planner_ui.dart';

/// Step 2 of planning: the destinations the backend proposes.
///
/// A proposal is not a decision. The Traveler selects and deselects each one,
/// and the plan is only built from the selected list. Alternatively the
/// backend can choose a diverse, budget-fitting set with Auto-plan.
class RecommendationsScreen extends StatefulWidget {
  final bool pickedOnly;

  const RecommendationsScreen({super.key, this.pickedOnly = false});

  @override
  State<RecommendationsScreen> createState() => _RecommendationsScreenState();
}

class _RecommendationsScreenState extends State<RecommendationsScreen> {
  final PlannerStore _store = PlannerStore.instance;
  bool _showSelectedOnly = false;

  @override
  void initState() {
    super.initState();
    if (!widget.pickedOnly &&
        _store.recommendations.isEmpty &&
        !_store.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _store.load());
    }
  }

  Future<void> _continue({bool auto = false}) async {
    await _store.generate(auto: auto);
    if (!mounted) return;
    if (!_store.hasPlan) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _store.error ??
                'Select at least one destination before continuing.',
          ),
        ),
      );
      return;
    }
    if (_store.budget.overBudget) {
      final proceed = await _showOverBudget();
      if (!mounted || proceed != true) return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ItineraryScreen()),
    );
  }

  /// The counter pop-up for a plan past the budget ceiling.
  Future<bool?> _showOverBudget() {
    final prefs = _store.preferences;
    final budget = _store.budget;
    final ceiling = prefs.hasBudgetRange
        ? '${peso(prefs.budgetMin)}–${peso(prefs.budget)}'
        : peso(prefs.budget);
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Over budget'),
        content: Text(
          'This plan costs ${peso(budget.total)}, '
          '${peso(budget.remaining.abs())} over your $ceiling budget.\n\n'
          'You can keep it as it is, or go back and change the budget, '
          'vehicle, or picks.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Continue anyway'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _store.preferences;
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final trip = _store.selectedPlan;
        // The Hub tool follows the selected trip: its stops, not the draft.
        if (widget.pickedOnly && trip != null) {
          return _savedTripView(trip);
        }
        final recommendations = _store.recommendations;
        return PlannerScaffold(
          title: widget.pickedOnly
              ? 'Your destinations'
              : 'Recommended destinations',
          subtitle: widget.pickedOnly
              ? '${_store.selectedCount} destinations you picked'
              : '${prefs.travelers} travelers · ${prefs.days} days · '
                  '${peso(prefs.budget)} budget',
          bottomBar: widget.pickedOnly
              ? AppButton(
                  label: 'Edit picks',
                  icon: Icons.edit_rounded,
                  variant: ButtonVariant.secondary,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const RecommendationsScreen(),
                    ),
                  ),
                )
              : Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        label: 'Auto-plan',
                        icon: Icons.auto_awesome_rounded,
                        variant: ButtonVariant.secondary,
                        busy: _store.generating,
                        onTap: _store.generating
                            ? null
                            : () => _continue(auto: true),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppButton(
                        label: _store.generating
                            ? 'Building…'
                            : 'Continue (${_store.selectedCount})',
                        icon: Icons.arrow_forward_rounded,
                        busy: _store.generating,
                        onTap: _store.selectedCount == 0 || _store.generating
                            ? null
                            : _continue,
                      ),
                    ),
                  ],
                ),
          children: [
            if (widget.pickedOnly) ...[
              if (_store.selectedAttractions.isEmpty)
                PlannerEmpty(
                  icon: Icons.place_rounded,
                  title: 'No destinations picked yet',
                  message: 'Pick destinations while planning a trip to see '
                      'them here.',
                )
              else
                for (final attraction in _store.selectedAttractions) ...[
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(attraction.name, style: context.text.bodyStrong),
                        const SizedBox(height: 2),
                        Text(
                          '${attraction.category} · '
                          '${attraction.rating.toStringAsFixed(1)} ★',
                          style: context.text.caption,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(attraction.description, style: context.text.caption),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
            ] else ...[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Destinations are ranked by the oneVenture server using '
                      'your interests, notes, and distance from '
                      '${prefs.startFromCurrentLocation ? 'where you are now' : prefs.startName}.',
                      style: context.text.label,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        AppBadge(
                          label: '${_store.selectedCount} selected',
                          tone: BadgeTone.accent,
                          icon: Icons.check_circle_rounded,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Flexible(
                          child: Text(
                            '${recommendations.length} suggestions',
                            style: context.text.caption,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: FilterChip(
                  label: const Text('Show selected only'),
                  selected: _showSelectedOnly,
                  onSelected: (v) => setState(() => _showSelectedOnly = v),
                ),
              ),
              if (_store.loading)
                const PlannerLoading(message: 'Ranking destinations…')
              else if (_store.error != null && recommendations.isEmpty)
                PlannerError(message: _store.error!, onRetry: _store.load)
              else if (recommendations.isEmpty)
                PlannerEmpty(
                  icon: Icons.travel_explore_rounded,
                  title: 'No destinations found',
                  message: 'The server returned no approved destinations for '
                      'this request. Change the starting location or add '
                      'approved places in Admin, then reload.',
                  action: AppButton(
                    label: 'Reload suggestions',
                    icon: Icons.refresh_rounded,
                    variant: ButtonVariant.secondary,
                    onTap: _store.load,
                  ),
                )
              else
                for (final recommendation in (_showSelectedOnly
                    ? recommendations
                        .where((r) => _store.isSelected(r.destinationId))
                        .toList()
                    : recommendations)) ...[
                  _RecommendationCard(
                    recommendation: recommendation,
                    selected: _store.isSelected(recommendation.destinationId),
                    onTap: () =>
                        _store.toggleDestination(recommendation.destinationId),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
            ],
            const SizedBox(height: AppSpacing.sm),
            const PlannerDemoNote(),
          ],
        );
      },
    );
  }

  /// The stops of the trip the Planner follows.
  Widget _savedTripView(Trip trip) {
    return PlannerScaffold(
      title: 'Your destinations',
      subtitle: '${trip.name} · ${trip.stops.length} stops',
      children: [
        PlannerSection(
          title: 'Stops in the selected trip',
          caption: 'The same stops and order saved with this trip.',
          child: trip.destinations.isEmpty
              ? const PlannerEmpty(
                  icon: Icons.place_rounded,
                  title: 'No stops saved',
                  message: 'Plan a new trip to add stops to this trip.',
                )
              : Column(
                  children: [
                    for (var i = 0; i < trip.destinations.length; i++) ...[
                      _SavedStopCard(
                        destination: trip.destinations[i],
                        index: i + 1,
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
  }
}

/// One stop of the trip the Planner follows.
class _SavedStopCard extends StatelessWidget {
  final Destination destination;
  final int index;

  const _SavedStopCard({required this.destination, required this.index});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.appColors.surfaceAlt,
              borderRadius: AppRadius.allMd,
            ),
            child: Text('$index', style: context.text.caption),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  destination.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodyStrong,
                ),
                const SizedBox(height: 2),
                Text(
                  '${destination.category} · ${destination.town} · '
                  '${destination.rating.toStringAsFixed(1)} ★',
                  maxLines: 2,
                  style: context.text.caption,
                ),
              ],
            ),
          ),
          if ((destination.entranceFeePhp ?? 0) > 0)
            Text(peso(destination.entranceFeePhp!), style: context.text.caption),
        ],
      ),
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  final ItineraryCandidate recommendation;
  final bool selected;
  final VoidCallback onTap;

  const _RecommendationCard({
    required this.recommendation,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final candidate = recommendation;
    return AppCard(
      borderColor: selected ? context.appColors.primary : null,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.appColors.surfaceAlt,
                  borderRadius: AppRadius.allMd,
                ),
                child: Icon(
                  selected ? Icons.check_rounded : Icons.place_rounded,
                  size: 20,
                  color:
                      selected ? context.appColors.primary : context.appColors.textSecondary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      candidate.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      candidate.reason,
                      maxLines: 2,
                      style: context.text.caption,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? context.appColors.primary : context.appColors.textFaint,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              AppBadge(label: candidate.category),
              AppBadge(
                label: '${candidate.rating.toStringAsFixed(1)} ★',
                tone: BadgeTone.warning,
              ),
              AppBadge(
                label: candidate.entranceFee <= 0
                    ? 'Free entrance'
                    : '${peso(candidate.entranceTotal)} entrance',
                tone: BadgeTone.success,
              ),
              AppBadge(
                label: '~${peso(candidate.estimatedTripCost)} round trip',
                tone: BadgeTone.accent,
              ),
              AppBadge(label: candidate.town),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(candidate.description, style: context.text.caption),
        ],
      ),
    );
  }
}
