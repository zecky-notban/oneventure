import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_loading.dart';
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/place_service.dart';
import '../../data/poi_categories.dart';
import 'place_form_screen.dart';

/// The Place Owner's home: every place they own, with a summary of the menu or
/// room rates they publish and the actions to add, edit, or remove one.
class PlaceListScreen extends StatefulWidget {
  /// Switches the shell to the "Find a place" tab.
  final VoidCallback onBrowse;

  const PlaceListScreen({super.key, required this.onBrowse});

  @override
  State<PlaceListScreen> createState() => _PlaceListScreenState();
}

class _PlaceListScreenState extends State<PlaceListScreen> {
  final PlaceStore _store = PlaceStore.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_store.ensureLoaded());
  }

  Future<void> _openForm([Destination? place]) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlaceFormScreen(place: place),
      ),
    );
    if (!mounted || result == null) return;
    showAppSnack(
      context,
      switch (result) {
        'submitted' =>
          'Place submitted. Your LGU Admin will review it first.',
        'draft' =>
          'Saved as a draft. Attach a supporting document to submit it.',
        _ => 'Place updated.',
      },
    );
  }

  Future<void> _confirmDelete(Destination place) async {
    final id = place.serverId;
    if (id == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove place?',
      message:
          '"${place.name}" will be removed from the traveler map and Explore. '
          'The menu or room rates attached to it are removed too.',
      confirmLabel: 'Remove',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed || !mounted) return;
    try {
      await _store.delete(id);
      if (mounted) showAppSnack(context, 'Place removed.');
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final places = _store.places;
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _store.loadMine,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.lg,
                AppSpacing.screenH,
                AppSpacing.xl,
              ),
              children: [
                AppPageHeader(
                  title: 'My places',
                  subtitle: places.isEmpty
                      ? 'Add the restaurant, stay, or attraction you operate.'
                      : '${places.length} '
                          '${places.length == 1 ? 'place' : 'places'} on your '
                          'account.',
                  trailing: AppButton.icon(
                    icon: Icons.add_rounded,
                    tooltip: 'Add place',
                    onTap: () => _openForm(),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_store.loading && places.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                    child: AppLoading(label: 'Loading your places…'),
                  )
                else if (_store.error != null && places.isEmpty)
                  AppEmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'Could not load your places',
                    message: _store.error!,
                    action: AppButton(
                      label: 'Try again',
                      icon: Icons.refresh_rounded,
                      onTap: _store.loadMine,
                    ),
                  )
                else if (places.isEmpty)
                  AppEmptyState(
                    icon: Icons.storefront_rounded,
                    title: 'No places yet',
                    message:
                        'Add the first restaurant, transient, or attraction you '
                        'operate, or request to take over a place that is '
                        'already on the map.',
                    action: Column(
                      children: [
                        AppButton(
                          key: const Key('place-add-first'),
                          label: 'Add your first place',
                          icon: Icons.add_rounded,
                          onTap: () => _openForm(),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        AppButton(
                          label: 'Request an existing place',
                          icon: Icons.travel_explore_rounded,
                          variant: ButtonVariant.secondary,
                          onTap: widget.onBrowse,
                        ),
                      ],
                    ),
                  )
                else ...[
                  for (final place in places)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _PlaceCard(
                        place: place,
                        onEdit: () => _openForm(place),
                        onDelete: () => _confirmDelete(place),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  AppButton(
                    label: 'Request an existing place',
                    icon: Icons.travel_explore_rounded,
                    variant: ButtonVariant.secondary,
                    onTap: widget.onBrowse,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PlaceStatus extends StatelessWidget {
  final Destination place;

  const _PlaceStatus({required this.place});

  @override
  Widget build(BuildContext context) {
    final (label, tone) = place.isLive
        ? ('Live', BadgeTone.success)
        : place.isDraft
            ? ('Draft', BadgeTone.neutral)
            : place.isRejected
                ? ('Rejected', BadgeTone.warning)
                : place.isAwaitingLgu
                    ? ('LGU review', BadgeTone.warning)
                    : ('Admin review', BadgeTone.neutral);
    return AppBadge(label: label, tone: tone);
  }
}

class _PlaceCard extends StatelessWidget {
  final Destination place;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _PlaceCard({
    required this.place,
    required this.onEdit,
    required this.onDelete,
  });

  String get _detail {
    if (place.isRestaurant) {
      if (place.menu.isEmpty) return 'No menu published yet — tap to add dishes.';
      final average = place.avgMealCostPhp ??
          place.menu.fold<double>(0, (sum, item) => sum + item.pricePhp) /
              place.menu.length;
      return '${place.menu.length} menu '
          '${place.menu.length == 1 ? 'item' : 'items'} · avg '
          '₱${average.toStringAsFixed(2)}';
    }
    if (place.isTransient) {
      if (place.rates.isEmpty) {
        return 'No room rates published yet — tap to add options.';
      }
      final cheapest = place.rates
          .map((rate) => rate.pricePerNightPhp)
          .reduce((a, b) => a < b ? a : b);
      return '${place.rates.length} '
          '${place.rates.length == 1 ? 'rate option' : 'rate options'} · from '
          '₱${cheapest.toStringAsFixed(2)} / night';
    }
    return place.description.trim().isEmpty
        ? 'No description yet — tap to add details.'
        : place.description;
  }

  @override
  Widget build(BuildContext context) {
    final location = place.town.isEmpty ? place.address : place.town;
    return AppCard(
      onTap: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: context.appColors.primary.withValues(alpha: 0.10),
                  borderRadius: AppRadius.allSm,
                ),
                child: Icon(
                  PoiCategories.iconFor(place.category),
                  size: 19,
                  color: context.appColors.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppBadge(
                          label: place.category,
                          tone: place.isRestaurant
                              ? BadgeTone.food
                              : BadgeTone.neutral,
                        ),
                        _PlaceStatus(place: place),
                        if (location != null && location.isNotEmpty)
                          Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.captionMuted,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit place',
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                tooltip: 'Remove place',
                onPressed: onDelete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: context.appColors.coral,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            _detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: place.isRestaurant && place.menu.isEmpty ||
                    place.isTransient && place.rates.isEmpty
                ? context.text.captionIn(context.appColors.amber)
                : context.text.caption,
          ),
        ],
      ),
    );
  }
}
