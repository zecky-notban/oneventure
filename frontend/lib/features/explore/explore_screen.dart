import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/smart_image.dart';
import '../../core/widgets/star_rating.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../data/poi_categories.dart';
import '../planner/trip_setup_screen.dart';
import 'destination_detail_screen.dart';
import 'explore_map.dart';

/// Browse and search destinations and restaurants, as a list or a map.
///
/// Destinations are loaded progressively (10 at a time) from the backend,
/// like a social feed: scroll to the bottom to fetch the next page, pull down
/// to refresh. Search and category changes reset pagination.
class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  static const int _pageSize = 10;
  static const Duration _searchDebounce = Duration(milliseconds: 400);

  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  String _query = '';
  String _category = 'All';
  bool _showMap = false;
  String? _selectedId;

  List<Destination> _items = const [];
  bool _initialLoading = true;
  bool _loadingMore = false;
  bool _refreshing = false;
  bool _hasMore = false;
  int _offset = 0;
  String? _error;

  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    // Fully online: the list starts empty and fills from the backend.
    _loadFirst();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 240) {
      _loadMore();
    }
  }

  String? _apiCategory() => PoiCategories.apiCategoryFor(_category);

  Future<void> _loadFirst({bool refresh = false}) async {
    if (_refreshing && !refresh) return;
    if (refresh) setState(() => _refreshing = true);
    setState(() {
      _initialLoading = !refresh && _items.isEmpty;
      _error = null;
    });
    try {
      final page = await ApiClient.instance.getDestinationsPage(
        limit: _pageSize,
        offset: 0,
        search: _query,
        category: _apiCategory(),
      );
      if (!mounted) return;
      final items = page.items
          .map((e) => _fromApi(e as Map<String, dynamic>))
          .toList();
      AppStore.instance.registerDiscoveredDestinations(items);
      setState(() {
        _items = items;
        _offset = items.length;
        _hasMore = page.hasMore;
        _initialLoading = false;
        _refreshing = false;
      });
    } catch (e) {
      // No offline fallback: the app is fully online, so a failed fetch shows
      // the error state with a retry instead of stale data.
      if (!mounted) return;
      setState(() {
        _initialLoading = false;
        _refreshing = false;
        _error = e is ApiException
            ? e.message
            : 'Could not load places. Check your internet and try again.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _initialLoading || _refreshing || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await ApiClient.instance.getDestinationsPage(
        limit: _pageSize,
        offset: _offset,
        search: _query,
        category: _apiCategory(),
      );
      if (!mounted) return;
      final incoming = page.items
          .map((e) => _fromApi(e as Map<String, dynamic>))
          .toList();
      AppStore.instance.registerDiscoveredDestinations(incoming);
      final seen = _items.map((d) => d.id).toSet();
      final merged = [..._items];
      for (final d in incoming) {
        if (!seen.contains(d.id)) {
          merged.add(d);
          seen.add(d.id);
        }
      }
      setState(() {
        _items = merged;
        _offset = merged.length;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasMore = false;
        _loadingMore = false;
      });
    }
  }

  void _onSearchChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(_searchDebounce, () {
      if (!mounted) return;
      setState(() => _query = v);
      _loadFirst();
    });
  }

  void _onCategoryChanged(String c) {
    setState(() => _category = c);
    _loadFirst();
  }

  Destination _fromApi(Map<String, dynamic> json) {
    final dest = Destination.fromJson(json);
    final sid = (json['destination_id'] as num?)?.toInt();
    return sid == null ? dest : dest.copyWith(serverId: sid);
  }

  void _open(Destination destination) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DestinationDetailScreen(destinationId: destination.id),
      ),
    );
  }

  /// Opens the planner from Explore, keeping whatever is already picked.
  void _openPlanner() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const TripSetupScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final wide = !context.isCompact;
    final map = ExploreMap(
      key: const ValueKey('map'),
      spots: items,
      selectedId: _selectedId,
      onSelect: (id) => setState(() => _selectedId = id),
      discover: true,
      search: _query,
      category: _category,
      onOpenDetails: _open,
    );
    final list = RefreshIndicator(
      onRefresh: () => _loadFirst(refresh: true),
      child: _buildList(items),
    );
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.lg,
              AppSpacing.screenH,
              AppSpacing.md,
            ),
            child: ContentClamp(
              maxWidth: ContentWidth.wide,
              child: Column(
                children: [
                  AppPageHeader(
                    title: 'Discover',
                    trailing: IconButton(
                      tooltip: 'Trip planner',
                      onPressed: _openPlanner,
                      icon: const Icon(Icons.travel_explore_rounded),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  // Wide windows: one toolbar row instead of a stacked column,
                  // so the browse area keeps the vertical space.
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: AppSearchField(
                            controller: _searchCtrl,
                            hintText: 'Search a place, town, or category',
                            onChanged: _onSearchChanged,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        SizedBox(
                          width: 240,
                          child: AppDropdown<String>(
                            label: 'Category filter',
                            value: _category,
                            prefixIcon: Icons.category_outlined,
                            items: [
                              for (final category in PoiCategories.filterValues)
                                DropdownMenuItem(
                                  value: category,
                                  child: Text(category),
                                ),
                            ],
                            onChanged: (v) => _onCategoryChanged(v ?? 'All'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: _MapToggle(
                            value: _showMap,
                            onChanged: (v) => setState(() {
                              _showMap = v;
                              _selectedId = null;
                            }),
                          ),
                        ),
                      ],
                    )
                  else ...[
                    AppSearchField(
                      controller: _searchCtrl,
                      hintText: 'Search a place, town, or category',
                      onChanged: _onSearchChanged,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppDropdown<String>(
                      label: 'Category filter',
                      value: _category,
                      prefixIcon: Icons.category_outlined,
                      items: [
                        for (final category in PoiCategories.filterValues)
                          DropdownMenuItem(
                            value: category,
                            child: Text(category),
                          ),
                      ],
                      onChanged: (v) => _onCategoryChanged(v ?? 'All'),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _MapToggle(
                      value: _showMap,
                      onChanged: (v) => setState(() {
                        _showMap = v;
                        _selectedId = null;
                      }),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: AppDuration.med,
              // Wide windows show the browse list and the map side by side —
              // the phone's either/or toggle only collapses the map panel.
              child: wide
                  ? (_showMap
                      ? Row(
                          key: const ValueKey('split'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 2,
                              child: list,
                            ),
                            const VerticalDivider(),
                            Expanded(
                              flex: 3,
                              child: map,
                            ),
                          ],
                        )
                      : ContentClamp(
                          maxWidth: ContentWidth.wide,
                          child: list,
                        ))
                  : (_showMap
                      ? map
                      : list),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(List<Destination> items) {
    if (_initialLoading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 120),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (_error != null && items.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 80),
          Center(
            child: Column(
              children: [
                Text(_error!, style: context.text.caption),
                const SizedBox(height: AppSpacing.md),
                TextButton(onPressed: _loadFirst, child: const Text('Retry')),
              ],
            ),
          ),
        ],
      );
    }
    if (items.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 80),
          Center(
            child: AppEmptyState(
              icon: Icons.travel_explore_rounded,
              title: 'No places found',
              message: 'Try another keyword or clear the category filter.',
            ),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Phones keep the single column. Tablets and desktops use a responsive
        // grid instead of stretching one card across the window.
        if (constraints.maxWidth < 720) {
          return ListView.separated(
            key: const ValueKey('list'),
            controller: _scrollCtrl,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              0,
              AppSpacing.screenH,
              context.isCompact
                  ? AppSpacing.bottomNavClearance
                  : AppSpacing.xxl,
            ),
            itemCount: items.length + (_loadingMore ? 1 : 0),
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
            itemBuilder: (context, i) {
              if (i >= items.length) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              return _ExploreCard(
                destination: items[i],
                onTap: () => _open(items[i]),
              );
            },
          );
        }
        final columns = constraints.maxWidth >= 1180 ? 3 : 2;
        final side = constraints.maxWidth > 1400
            ? (constraints.maxWidth - 1400) / 2 + AppSpacing.screenH
            : AppSpacing.screenH;
        return GridView.builder(
          key: const ValueKey('grid'),
          controller: _scrollCtrl,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            side,
            0,
            side,
            context.isCompact
                ? AppSpacing.bottomNavClearance
                : AppSpacing.xxl,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: AppSpacing.md,
            mainAxisSpacing: AppSpacing.md,
            mainAxisExtent: 148,
          ),
          itemCount: items.length + (_loadingMore ? 1 : 0),
          itemBuilder: (context, i) {
            if (i >= items.length) {
              return const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              );
            }
            return _ExploreCard(
              destination: items[i],
              onTap: () => _open(items[i]),
            );
          },
        );
      },
    );
  }
}

class _ExploreCard extends StatelessWidget {
  final Destination destination;
  final VoidCallback onTap;

  const _ExploreCard({required this.destination, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: AppRadius.allSm,
            child: SizedBox(
              width: 92,
              height: 92,
              child: SmartImage(
                url: destination.coverImageUrl,
                fallbackIcon: PoiCategories.iconFor(destination.category),
                cacheWidth: 320,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    AppBadge(
                      label: destination.category,
                      tone: destination.isRestaurant
                          ? BadgeTone.food
                          : BadgeTone.warning,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  destination.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodyStrong,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 13,
                      color: context.appColors.textFaint,
                    ),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Text(
                        destination.town,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.captionMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                AppStarRating(
                  rating: AppStore.instance.ratingFor(destination),
                  count: AppStore.instance.ratingCountFor(destination),
                  size: 13,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  destination.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
    );
  }
}

/// The map/list switch row.
class _MapToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _MapToggle({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value ? 'Map view' : 'List view',
          style: context.text.label,
        ),
        const SizedBox(width: AppSpacing.sm),
        Semantics(
          label: 'Toggle map view',
          toggled: value,
          child: Switch(
            value: value,
            activeThumbColor: context.appColors.onPrimary,
            activeTrackColor: context.appColors.primary,
            inactiveThumbColor: context.appColors.textFaint,
            inactiveTrackColor: context.appColors.surfaceAlt,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
