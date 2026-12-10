import 'package:flutter/material.dart';

import '../../core/app_nav.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/trip_estimator.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/smart_image.dart';
import '../../core/widgets/star_rating.dart';
import '../../data/app_store.dart';
import '../../data/auth_service.dart';
import '../../data/itinerary_models.dart';
import '../../data/models.dart';
import '../../data/planner_service.dart';
import '../auth/auth_prompt.dart';
import '../auth/profile_screen.dart';
import '../planner/budget_screen.dart';
import '../planner/itinerary_screen.dart';
import '../planner/planner_ui.dart';
import '../planner/recommendations_screen.dart';
import '../planner/trip_setup_screen.dart';

/// Home dashboard: the planner's draft or next saved trip, recommendations,
/// quick actions, and destination discovery.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        store,
        AuthService.instance,
        PlannerStore.instance,
      ]),
      builder: (context, _) {
        final signedIn = AuthService.instance.signedIn;
        final planner = PlannerStore.instance;
        final savedPlan = planner.savedPlans.isEmpty
            ? null
            : planner.savedPlans.first;
        final recommendations = planner.recommendations;
        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.md,
              AppSpacing.screenH,
              AppSpacing.bottomNavClearance,
            ),
            children: [
              _HeroBanner(
                signedIn: signedIn,
                name: AuthService.instance.current?.name,
              ),
              const SizedBox(height: AppSpacing.lg),
              // The planner is the one place a trip lives now: show the draft
              // if the Traveler is building one, otherwise the next saved plan.
              if (planner.hasPlan) ...[
                _DraftPlanCard(
                  onItinerary: () => _open(context, const ItineraryScreen()),
                  onBudget: () => _open(context, const BudgetScreen()),
                ),
                const SizedBox(height: AppSpacing.lg),
              ] else if (savedPlan != null) ...[
                _SavedPlanCard(plan: savedPlan),
                const SizedBox(height: AppSpacing.lg),
              ] else ...[
                _StartPlanCard(onStart: () => openPlanSetup(context)),
                const SizedBox(height: AppSpacing.lg),
              ],
              _QuickActions(onPlan: () => openPlanSetup(context)),
              const SizedBox(height: AppSpacing.xl),
              AppSectionHeader(
                title: 'Recommended for you',
                actionLabel: recommendations.isEmpty ? null : 'See all',
                onAction: recommendations.isEmpty
                    ? null
                    : () => _open(context, const RecommendationsScreen()),
              ),
              const SizedBox(height: AppSpacing.md),
              if (recommendations.isEmpty)
                _RecommendationPrompt(onStart: () => openPlanSetup(context))
              else
                _RecommendationRow(
                  recommendations: recommendations.take(4).toList(),
                  onOpen: () => _open(context, const RecommendationsScreen()),
                ),
              const SizedBox(height: AppSpacing.xl),
              AppSectionHeader(
                title: 'Destinations to explore',
                actionLabel: 'See all',
                onAction: () => AppNav.instance.go(AppNav.explore),
              ),
              const SizedBox(height: AppSpacing.md),
              if (store.destinations.isEmpty)
                const AppEmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: "Destinations aren't loaded yet",
                  message:
                      'Connect to the internet once and SmarTour will load the'
                      'destination for offline use.',
                )
              else
                _DestinationRow(
                  destinations: store.destinations
                      .where((d) => !d.isRestaurant)
                      .take(4)
                      .toList(),
                ),
              const SizedBox(height: AppSpacing.xl),
              AppSectionHeader(
                title: 'Where to eat',
                actionLabel: 'See all',
                onAction: () => AppNav.instance.go(AppNav.explore),
              ),
              const SizedBox(height: AppSpacing.md),
              _FoodRow(restaurants: store.restaurants.take(4).toList()),
            ],
          ),
        );
      },
    );
  }
}

/// Opens a planner route from the Home tab.
void _open(BuildContext context, Widget screen) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
}

/// Starts a fresh plan with the recommender's four setup steps.
///
/// A new plan clears the previous inputs, so the start defaults to where the
/// Traveler is now instead of reusing the last trip's start.
void openPlanSetup(BuildContext context) {
  PlannerStore.instance.resetDraft(keepPreferences: false);
  _open(context, const TripSetupScreen());
}

String _greeting(String? name) {
  final hour = DateTime.now().hour;
  final salutation = switch (hour) {
    < 12 => 'GOOD MORNING',
    < 18 => 'GOOD AFTERNOON',
    _ => 'GOOD EVENING',
  };
  final trimmed = name?.trim() ?? '';
  final first = trimmed.isEmpty
      ? 'TRAVELER'
      : trimmed.split(RegExp(r'\s+')).first.toUpperCase();
  return '$salutation, $first';
}

/// Full-width hero with greeting, tagline, and the Plan Trip CTA.
class _HeroBanner extends StatelessWidget {
  final bool signedIn;
  final String? name;

  const _HeroBanner({required this.signedIn, required this.name});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: AppRadius.allLg,
      child: SizedBox(
        height: 232,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.surfaceAlt, AppColors.background],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _greeting(name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.overline.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      _ProfileButton(signedIn: signedIn),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const Text(
                    'Where will your next\nadventure take you?',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppType.displayFamily,
                      fontSize: 30,
                      height: 1.08,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.6,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      const Icon(
                        Icons.place_rounded,
                        color: AppColors.primary,
                        size: 15,
                      ),
                      const SizedBox(width: AppSpacing.xs + 1),
                      const Expanded(
                        child: Text(
                          'Travel. Explore. Discover.',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppType.bodyFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      SizedBox(
                        width: 132,
                        child: AppButton(
                          label: 'Plan Trip',
                          variant: ButtonVariant.primary,
                          onTap: () => openPlanSetup(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Avatar + label pill; tap opens the profile screen.
///
/// The label matters: on the light hero a bare initial is easy to miss, and
/// the Traveler needs an obvious way into Manage Profile.
class _ProfileButton extends StatelessWidget {
  final bool signedIn;

  const _ProfileButton({required this.signedIn});

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.current;
    final initial = (user?.name.isNotEmpty ?? false)
        ? user!.name[0].toUpperCase()
        : 'T';
    return Tooltip(
      message: signedIn ? 'Manage profile' : 'Log in',
      child: Material(
        color: AppColors.surface,
        borderRadius: AppRadius.allPill,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            final allowed = await ensureSignedIn(
              context,
              reason: 'Log in to manage your profile and keep your trips.',
            );
            if (!allowed || !context.mounted) return;
            await Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 4, AppSpacing.md, 4),
            decoration: BoxDecoration(
              borderRadius: AppRadius.allPill,
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.30),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    initial,
                    style: AppType.caption.copyWith(
                      color: AppColors.onPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  signedIn ? 'Profile' : 'Log in',
                  style: AppType.caption.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Four shortcuts to the thesis's main traveler flows.
class _QuickActions extends StatelessWidget {
  final VoidCallback onPlan;
  const _QuickActions({required this.onPlan});

  @override
  Widget build(BuildContext context) {
    final actions = [
      (
        icon: Icons.explore_rounded,
        label: 'Explore',
        caption: 'Places & food',
        onTap: () => AppNav.instance.go(AppNav.explore),
      ),
      (
        icon: Icons.auto_awesome_rounded,
        label: 'Plan a trip',
        caption: 'Get recommendations',
        onTap: onPlan,
      ),
      (
        icon: Icons.bookmark_rounded,
        label: 'My plans',
        caption: 'Saved itineraries',
        onTap: () => AppNav.instance.go(AppNav.planner),
      ),
      (
        icon: Icons.near_me_rounded,
        label: 'Track',
        caption: 'Live location',
        onTap: () => AppNav.instance.go(AppNav.track),
      ),
    ];

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppSpacing.sm,
      crossAxisSpacing: AppSpacing.sm,
      childAspectRatio: 2.25,
      children: [
        for (final action in actions)
          AppCard(
            onTap: action.onTap,
            padding: const EdgeInsets.all(AppSpacing.md),
            color: AppColors.surface,
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.10),
                    borderRadius: AppRadius.allSm,
                  ),
                  child: Icon(action.icon, size: 19, color: AppColors.primary),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        action.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.caption.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        action.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.captionMuted,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Horizontal destination cards.
class _DestinationRow extends StatelessWidget {
  final List<Destination> destinations;
  const _DestinationRow({required this.destinations});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 232,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: destinations.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
        itemBuilder: (context, i) =>
            _DestinationCard(destination: destinations[i]),
      ),
    );
  }
}

class _DestinationCard extends StatelessWidget {
  final Destination destination;
  const _DestinationCard({required this.destination});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 224,
      child: AppCard(
        padding: EdgeInsets.zero,
        clip: true,
        onTap: () => AppNav.instance.go(AppNav.explore),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SmartImage(
                    url: destination.coverImageUrl,
                    cacheWidth: 640,
                  ),
                  Positioned(
                    top: AppSpacing.sm,
                    left: AppSpacing.sm,
                    child: AppBadge(
                      label: destination.category,
                      tone: BadgeTone.warning,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    destination.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.bodyStrong,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(
                        Icons.place_outlined,
                        size: 13,
                        color: AppColors.textFaint,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          destination.town,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.captionMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  AppStarRating(
                    rating: AppStore.instance.ratingFor(destination),
                    count: AppStore.instance.ratingCountFor(destination),
                    size: 12,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Food-spot carousel.
class _FoodRow extends StatelessWidget {
  final List<Destination> restaurants;
  const _FoodRow({required this.restaurants});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 164,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: restaurants.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
        itemBuilder: (context, i) {
          final spot = restaurants[i];
          return SizedBox(
            width: 132,
            child: AppCard(
              padding: const EdgeInsets.all(AppSpacing.sm),
              onTap: () => AppNav.instance.go(AppNav.explore),
              child: Column(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: AppRadius.allSm,
                      child: SmartImage(
                        url: spot.coverImageUrl,
                        fallbackIcon: Icons.restaurant_rounded,
                        cacheWidth: 400,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    spot.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.caption.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    spot.town,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.captionMuted,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The plan currently being built, with shortcuts into its itinerary and
/// budget. Mirrors the draft card on the Planner tab.
class _DraftPlanCard extends StatelessWidget {
  final VoidCallback onItinerary;
  final VoidCallback onBudget;

  const _DraftPlanCard({required this.onItinerary, required this.onBudget});

  @override
  Widget build(BuildContext context) {
    final store = PlannerStore.instance;
    final itinerary = store.itinerary;
    if (itinerary == null) return const SizedBox.shrink();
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
              Text(planDate(prefs.startDate), style: AppType.caption),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${itinerary.days.length}-day plan · ${itinerary.stops.length} stops',
            style: AppType.bodyStrong,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${km(itinerary.distanceKm)} · ${minutes(itinerary.travelTimeMin)} · '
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

/// A saved planner trip, shown on Home so it is easy to find after a restart.
class _SavedPlanCard extends StatelessWidget {
  final Trip plan;
  const _SavedPlanCard({required this.plan});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      onTap: () => AppNav.instance.go(AppNav.planner),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'SAVED TRIP',
                style: AppType.overline.copyWith(color: AppColors.primary),
              ),
              const Spacer(),
              AppBadge(label: plan.status.label, tone: BadgeTone.success),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            plan.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.title,
          ),
          const SizedBox(height: 2),
          Text(
            '${plan.stops.length} destinations · '
            '${TripEstimator.distance(plan.totalDistanceKm)} · '
            '${TripEstimator.peso(plan.expense)} fuel',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.caption,
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Open planner',
            icon: Icons.arrow_forward_rounded,
            variant: ButtonVariant.secondary,
            onTap: () => AppNav.instance.go(AppNav.planner),
          ),
        ],
      ),
    );
  }
}

/// The empty state for an account with no draft and no saved plans.
class _StartPlanCard extends StatelessWidget {
  final VoidCallback onStart;
  const _StartPlanCard({required this.onStart});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      borderColor: AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppBadge(
            label: 'Recommender',
            tone: BadgeTone.accent,
            icon: Icons.auto_awesome_rounded,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('No trip planned yet', style: AppType.title),
          const SizedBox(height: 2),
          Text(
            'Tell SmarTour your budget, party, and interests. It recommends '
            'destinations and builds the whole trip — fuel, meals, rooms, and '
            'the return home.',
            style: AppType.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Plan a trip',
            icon: Icons.route_rounded,
            onTap: onStart,
          ),
        ],
      ),
    );
  }
}

/// Invitation to run the recommender before any destinations are scored.
class _RecommendationPrompt extends StatelessWidget {
  final VoidCallback onStart;
  const _RecommendationPrompt({required this.onStart});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.surfaceAlt,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: AppRadius.allSm,
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              size: 19,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Not sure where to go?', style: AppType.bodyStrong),
                const SizedBox(height: 2),
                Text(
                  'SmarTour scores destinations against your budget, party, '
                  'and interests, then explains why each one fits.',
                  style: AppType.caption,
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: 'Get recommendations',
                  icon: Icons.auto_awesome_rounded,
                  variant: ButtonVariant.secondary,
                  onTap: onStart,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A horizontal strip of the planner's current recommendations.
class _RecommendationRow extends StatelessWidget {
  final List<ItineraryCandidate> recommendations;
  final VoidCallback onOpen;

  const _RecommendationRow({
    required this.recommendations,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 178,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: recommendations.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
        itemBuilder: (context, i) => _RecommendationCard(
          recommendation: recommendations[i],
          onTap: onOpen,
        ),
      ),
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  final ItineraryCandidate recommendation;
  final VoidCallback onTap;

  const _RecommendationCard({
    required this.recommendation,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 232,
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
                const Spacer(),
                Flexible(
                  child: AppBadge(
                    label: '~${peso(recommendation.estimatedTripCost)}',
                    tone: BadgeTone.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              recommendation.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.bodyStrong,
            ),
            const SizedBox(height: 2),
            Text(
              '${recommendation.category} · '
              '${recommendation.rating.toStringAsFixed(1)} ★',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.captionMuted,
            ),
            const SizedBox(height: AppSpacing.xs),
            Expanded(
              child: Text(
                recommendation.reason,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppType.caption,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${recommendation.distanceKm.toStringAsFixed(1)} km away',
              style: AppType.captionMuted,
            ),
          ],
        ),
      ),
    );
  }
}
