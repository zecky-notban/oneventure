import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_loading.dart';
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/station_service.dart';
import 'station_form_screen.dart';

/// The LGU Admin's station list: every station in their municipality, with the
/// prices they publish, plus the actions to add, edit, or remove one. A new
/// station still needs the final Admin approval before travelers see it.
class StationListScreen extends StatefulWidget {
  const StationListScreen({super.key});

  @override
  State<StationListScreen> createState() => _StationListScreenState();
}

class _StationListScreenState extends State<StationListScreen> {
  final StationStore _store = StationStore.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_store.ensureLoaded());
  }

  Future<void> _openForm([Destination? station]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => StationFormScreen(station: station),
      ),
    );
    if (!mounted || saved != true) return;
    showAppSnack(
      context,
      station == null ? 'Station added.' : 'Station updated.',
    );
  }

  Future<void> _confirmDelete(Destination station) async {
    final id = station.serverId;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove station?'),
        content: Text(
          '"${station.name}" and its fuel prices will be removed from the '
          'map and the traveler fuel lists.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _store.delete(id);
      if (mounted) showAppSnack(context, 'Station removed.');
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final stations = _store.stations;
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _store.load,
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
                  title: 'My stations',
                  subtitle: stations.isEmpty
                      ? 'Add the gas stations in your municipality and the '
                          'prices each one charges.'
                      : '${stations.length} '
                          '${stations.length == 1 ? 'station' : 'stations'} '
                          'in your municipality.',
                  trailing: AppButton.icon(
                    icon: Icons.add_rounded,
                    tooltip: 'Add station',
                    onTap: () => _openForm(),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_store.loading && stations.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                    child: AppLoading(label: 'Loading your stations…'),
                  )
                else if (_store.error != null && stations.isEmpty)
                  AppEmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'Could not load your stations',
                    message: _store.error!,
                    action: AppButton(
                      label: 'Try again',
                      icon: Icons.refresh_rounded,
                      onTap: _store.load,
                    ),
                  )
                else if (stations.isEmpty)
                  AppEmptyState(
                    icon: Icons.local_gas_station_rounded,
                    title: 'No stations yet',
                    message:
                        'Add the first gas station in your municipality. A new '
                        'station stays pending until the super admin approves '
                        'it.',
                    action: AppButton(
                      key: const Key('station-add-first'),
                      label: 'Add your first station',
                      icon: Icons.add_rounded,
                      onTap: () => _openForm(),
                    ),
                  )
                else
                  for (final station in stations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _StationCard(
                        station: station,
                        onEdit: () => _openForm(station),
                        onDelete: () => _confirmDelete(station),
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StationCard extends StatelessWidget {
  final Destination station;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _StationCard({
    required this.station,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final location = station.town.isEmpty ? station.address : station.town;
    return AppCard(
      onTap: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: context.appColors.amber.withValues(alpha: 0.12),
                  borderRadius: AppRadius.allSm,
                ),
                child: Icon(
                  Icons.local_gas_station_rounded,
                  size: 19,
                  color: context.appColors.amber,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      station.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    const SizedBox(height: 3),
                    _StationStatus(station: station),
                    if (location != null && location.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.captionMuted,
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit station',
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                tooltip: 'Remove station',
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
          if (station.stationPrices.isEmpty && station.fuelPricePhp == null)
            Text(
              'No prices published yet — tap to add them.',
              style: context.text.captionIn(context.appColors.amber),
            )
          else
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final fuelType in StationFuelTypes.all)
                  if (station.stationPrices[fuelType] != null)
                    _PriceChip(
                      label: StationFuelTypes.label(fuelType),
                      price: station.stationPrices[fuelType]!,
                    ),
                if (station.stationPrices.isEmpty &&
                    station.fuelPricePhp != null)
                  _PriceChip(
                    label: 'Single price',
                    price: station.fuelPricePhp!,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _StationStatus extends StatelessWidget {
  final Destination station;

  const _StationStatus({required this.station});

  @override
  Widget build(BuildContext context) {
    final (label, tone) = station.isLive
        ? ('Live', BadgeTone.success)
        : station.isRejected
            ? ('Rejected', BadgeTone.warning)
            : ('Waiting for admin', BadgeTone.warning);
    return Align(
      alignment: Alignment.centerLeft,
      child: AppBadge(label: label, tone: tone),
    );
  }
}

class _PriceChip extends StatelessWidget {
  final String label;
  final double price;

  const _PriceChip({required this.label, required this.price});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: context.appColors.surfaceAlt,
        borderRadius: AppRadius.allPill,
      ),
      child: Text(
        '$label · ₱${price.toStringAsFixed(2)}',
        style: context.text.caption.copyWith(fontSize: 11),
      ),
    );
  }
}
