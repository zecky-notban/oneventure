import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_info_note.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/listing_media.dart';
import '../../core/widgets/smart_image.dart';
import '../../core/widgets/star_rating.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../data/poi_categories.dart';
import '../auth/auth_prompt.dart';
import '../track/track_screen.dart';
import 'explore_map.dart';

/// Complete information about one destination, with Navigate.
class DestinationDetailScreen extends StatelessWidget {
  final String destinationId;

  const DestinationDetailScreen({super.key, required this.destinationId});

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final destination = store.destinationById(destinationId);
        if (destination == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Destination')),
            body: const Center(
              child: Text('This destination is no longer available.'),
            ),
          );
        }
        return Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverAppBar(
                expandedHeight: 280,
                pinned: true,
                backgroundColor: AppColors.background,
                foregroundColor: AppColors.textPrimary,
                leading: const BackButton(),
                flexibleSpace: FlexibleSpaceBar(
                  background: SmartImage(
                    url: destination.coverImageUrl,
                    fallbackIcon: PoiCategories.iconFor(destination.category),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screenH,
                    AppSpacing.lg,
                    AppSpacing.screenH,
                    AppSpacing.xxl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppBadge(
                        label: destination.category,
                        tone: destination.isRestaurant
                            ? BadgeTone.food
                            : BadgeTone.warning,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(destination.name, style: AppType.display),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          const Icon(
                            Icons.place_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              destination.address ?? destination.town,
                              style: AppType.label,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      AppStarRating(
                        rating: store.ratingFor(destination),
                        count: store.ratingCountFor(destination),
                        size: 18,
                      ),
                      if (destination.images.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        ListingGallery(
                          images: destination.images,
                          fallbackIcon: PoiCategories.iconFor(
                            destination.category,
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      Text(destination.description, style: AppType.body),
                      if (destination.isGasStation &&
                          (destination.stationPrices.isNotEmpty ||
                              destination.fuelPricePhp != null)) ...[
                        const SizedBox(height: AppSpacing.lg),
                        _StationPricesCard(destination: destination),
                      ],
                      if (destination.isRestaurant &&
                          destination.menu.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        _MenuCard(destination: destination),
                      ],
                      if (destination.isTransient &&
                          destination.rates.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        _RatesCard(destination: destination),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      _OpeningHoursCard(destination: destination),
                      if (destination.website != null ||
                          destination.phone != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _ContactCard(destination: destination),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      _RateCard(
                        destination: destination,
                        myRating: store.myRatingFor(destination.id),
                        onRate: (stars) async {
                          final allowed = await confirmLogin(
                            context,
                            message:
                                'You need to log in first to rate this '
                                'place.',
                          );
                          if (!allowed || !context.mounted) return;
                          store.rateDestination(destination.id, stars);
                          if (!context.mounted) return;
                          showAppSnack(
                            context,
                            'Thanks! You rated ${destination.name} '
                            '$stars star${stars == 1 ? '' : 's'}.',
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      SizedBox(
                        height: 220,
                        child: ClipRRect(
                          borderRadius: AppRadius.allLg,
                          child: ExploreMap(
                            spots: [destination],
                            selectedId: destination.id,
                            onSelect: (_) {},
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      AppButton(
                        label: 'Navigate here',
                        icon: Icons.near_me_rounded,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => TrackScreen(
                              initialDestinationId: destination.id,
                              showBack: true,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      AppInfoNote(
                        message: 'The map uses OpenStreetMap data. Location '
                            'details are maintained by the oneVenture team.',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Every fuel product the station publishes, with its pump price.
class _StationPricesCard extends StatelessWidget {
  final Destination destination;

  const _StationPricesCard({required this.destination});

  @override
  Widget build(BuildContext context) {
    final prices = destination.stationPrices;
    final entries = <({String label, double price})>[
      if (prices.isEmpty && destination.fuelPricePhp != null)
        (label: 'Pump price', price: destination.fuelPricePhp!)
      else
        for (final fuelType in StationFuelTypes.all)
          if (prices[fuelType] != null)
            (
              label: StationFuelTypes.label(fuelType),
              price: prices[fuelType]!,
            ),
    ];
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.12),
                  borderRadius: AppRadius.allSm,
                ),
                child: const Icon(
                  Icons.local_gas_station_rounded,
                  size: 18,
                  color: AppColors.amber,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Text('Fuel prices', style: AppType.bodyStrong),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(child: Text(entry.label, style: AppType.label)),
                  Text(
                    '₱${entry.price.toStringAsFixed(2)} / L',
                    style: AppType.bodyStrong.copyWith(
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The menu a restaurant/cafe owner published.
class _MenuCard extends StatelessWidget {
  final Destination destination;

  const _MenuCard({required this.destination});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.coral.withValues(alpha: 0.12),
                  borderRadius: AppRadius.allSm,
                ),
                child: const Icon(
                  Icons.restaurant_menu_rounded,
                  size: 18,
                  color: AppColors.coral,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Menu', style: AppType.bodyStrong),
                    Text(
                      '${destination.menu.length} '
                      '${destination.menu.length == 1 ? 'item' : 'items'}',
                      style: AppType.captionMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < destination.menu.length; i++) ...[
            if (i > 0) const Divider(height: AppSpacing.lg),
            _MenuRow(item: destination.menu[i]),
          ],
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final MenuItem item;

  const _MenuRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final description = item.description?.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      item.name,
                      style: AppType.bodyStrong,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (item.category != null &&
                      item.category!.trim().isNotEmpty) ...[
                    const SizedBox(width: AppSpacing.xs),
                    AppBadge(label: item.category!, tone: BadgeTone.neutral),
                  ],
                ],
              ),
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.captionMuted,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Text(
          '₱${item.pricePhp.toStringAsFixed(2)}',
          style: AppType.bodyStrong.copyWith(color: AppColors.primary),
        ),
      ],
    );
  }
}

/// The room/rate options a transient or hotel owner published.
class _RatesCard extends StatelessWidget {
  final Destination destination;

  const _RatesCard({required this.destination});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  borderRadius: AppRadius.allSm,
                ),
                child: const Icon(
                  Icons.bedroom_parent_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Room & rates', style: AppType.bodyStrong),
                    Text(
                      '${destination.rates.length} '
                      '${destination.rates.length == 1 ? 'option' : 'options'}',
                      style: AppType.captionMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < destination.rates.length; i++) ...[
            if (i > 0) const Divider(height: AppSpacing.lg),
            _RateRow(rate: destination.rates[i]),
          ],
        ],
      ),
    );
  }
}

class _RateRow extends StatelessWidget {
  final PlaceRate rate;

  const _RateRow({required this.rate});

  @override
  Widget build(BuildContext context) {
    final description = rate.description?.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rate.label, style: AppType.bodyStrong),
              const SizedBox(height: 2),
              Text(
                'Good for ${rate.capacity} '
                '${rate.capacity == 1 ? 'guest' : 'guests'}',
                style: AppType.captionMuted,
              ),
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.captionMuted,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '₱${rate.pricePerNightPhp.toStringAsFixed(2)}',
              style: AppType.bodyStrong.copyWith(color: AppColors.primary),
            ),
            Text('per night', style: AppType.captionMuted),
            if (rate.pricePerPersonPhp != null)
              Text(
                '₱${rate.pricePerPersonPhp!.toStringAsFixed(2)} / person',
                style: AppType.captionMuted,
              ),
          ],
        ),
      ],
    );
  }
}

/// Opening hours and any weekly closure note.
class _OpeningHoursCard extends StatelessWidget {
  final Destination destination;

  const _OpeningHoursCard({required this.destination});

  @override
  Widget build(BuildContext context) {
    final hours = destination.openingHours?.trim();
    final closed = destination.closedDays?.trim();
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: AppRadius.allSm,
            ),
            child: const Icon(
              Icons.schedule_rounded,
              size: 18,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Opening hours', style: AppType.bodyStrong),
                const SizedBox(height: 2),
                Text(
                  hours == null || hours.isEmpty ? 'Hours not listed' : hours,
                  style: AppType.label,
                ),
                if (closed != null && closed.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(closed, style: AppType.captionIn(AppColors.coral)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Website and phone, when the imported POI carried them.
class _ContactCard extends StatelessWidget {
  final Destination destination;

  const _ContactCard({required this.destination});

  @override
  Widget build(BuildContext context) {
    final website = destination.website?.trim();
    final phone = destination.phone?.trim();
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Contact', style: AppType.bodyStrong),
          if (website != null && website.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            _ContactRow(icon: Icons.public_rounded, value: website),
          ],
          if (phone != null && phone.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            _ContactRow(icon: Icons.call_outlined, value: phone),
          ],
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  final IconData icon;
  final String value;

  const _ContactRow({required this.icon, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 15, color: AppColors.primary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.label,
          ),
        ),
      ],
    );
  }
}

/// Lets the traveler submit a one-to-five-star rating.
class _RateCard extends StatelessWidget {
  final Destination destination;
  final int? myRating;
  final ValueChanged<int> onRate;

  const _RateCard({
    required this.destination,
    required this.myRating,
    required this.onRate,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.rate_review_outlined,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text('Rate this place', style: AppType.bodyStrong),
              ),
              if (myRating != null)
                AppBadge(label: 'You: $myRating★', tone: BadgeTone.warning),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            myRating == null
                ? 'Been here? Tap a star to add your rating.'
                : 'Tap another star to change your rating.',
            style: AppType.caption,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppStarInput(value: myRating ?? 0, onChanged: onRate),
        ],
      ),
    );
  }
}
