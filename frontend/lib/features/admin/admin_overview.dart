import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_page_header.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import 'lgu_admin_dialog.dart';

/// Admin landing screen: place counts by review state, tourist accounts, and
/// vehicle reference data.
///
/// The numbers come from `GET /admin/overview` in one round trip; the store
/// supplies live fallbacks while that request is in flight or offline. The
/// screen listens to the store so counts refresh after the Admin approves a
/// submission or edits a place.
class AdminOverview extends StatefulWidget {
  final ValueChanged<int> onNavigate;

  const AdminOverview({super.key, required this.onNavigate});

  @override
  State<AdminOverview> createState() => _AdminOverviewState();
}

class _AdminOverviewState extends State<AdminOverview> {
  final AppStore _store = AppStore.instance;
  Map<String, dynamic>? _overview;
  bool _fetchInFlight = false;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStoreChanged);
    _loadOverview();
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    // Approving submissions and editing rows all sync through the store;
    // refresh the dashboard counts then. The in-flight guard keeps a burst of
    // store notifications from stacking up requests.
    if (!_fetchInFlight) _loadOverview();
  }

  Future<void> _loadOverview() async {
    _fetchInFlight = true;
    try {
      final data = await ApiClient.instance.getAdminOverview();
      if (!mounted) return;
      setState(() => _overview = data);
    } catch (_) {
      // Offline or not signed in as Admin yet: the store fallbacks below keep
      // the screen meaningful, and the next store change retries.
    } finally {
      _fetchInFlight = false;
    }
  }

  Future<void> _addLguAdmin() async {
    await showAddLguAdminDialog(context);
    if (mounted) _loadOverview();
  }

  int? _places(String key) {
    final places = _overview?['places'] as Map<String, dynamic>?;
    return (places?[key] as num?)?.toInt();
  }

  int? get _travelers {
    final users = _overview?['users'] as Map<String, dynamic>?;
    return (users?['travelers'] as num?)?.toInt();
  }

  int? get _lguAdmins {
    final users = _overview?['users'] as Map<String, dynamic>?;
    return (users?['lgu_admins'] as num?)?.toInt();
  }

  int? get _pendingFinal {
    final reviews = _overview?['reviews'] as Map<String, dynamic>?;
    return (reviews?['pending_final'] as num?)?.toInt();
  }

  int? get _placeOwners {
    final users = _overview?['users'] as Map<String, dynamic>?;
    return (users?['place_owners'] as num?)?.toInt();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final destinations = _store.destinations;
        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.lg,
              AppSpacing.screenH,
              AppSpacing.xl,
            ),
            children: [
              const AppPageHeader(title: 'Admin Overview'),
              const SizedBox(height: AppSpacing.lg),
              // Two cards per row on a phone; four across once the window
              // keeps them near their phone width.
              LayoutBuilder(builder: (context, constraints) {
                final columns = constraints.maxWidth >= 720 ? 4 : 2;
                final cards = [
                  (
                    'Places',
                    '${_places('approved') ?? destinations.length}',
                    Icons.place_rounded,
                    context.appColors.primary,
                    () => widget.onNavigate(1),
                  ),
                  (
                    'Pending review',
                    _places('pending')?.toString() ?? '—',
                    Icons.fact_check_outlined,
                    context.appColors.amber,
                    () => widget.onNavigate(2),
                  ),
                  (
                    'Tourist accounts',
                    _travelers == null ? '—' : '$_travelers',
                    Icons.people_outline_rounded,
                    context.appColors.green,
                    null,
                  ),
                  (
                    'Vehicles',
                    _overview == null
                        ? '${_store.vehicles.length}'
                        : '${(_overview!['vehicles'] as num?)?.toInt() ?? _store.vehicles.length}',
                    Icons.directions_car_rounded,
                    context.appColors.amber,
                    () => widget.onNavigate(3),
                  ),
                  (
                    'LGU admins',
                    _lguAdmins?.toString() ?? '—',
                    Icons.account_balance_outlined,
                    context.appColors.primary,
                    null,
                  ),
                  (
                    'Place owners',
                    _placeOwners?.toString() ?? '—',
                    Icons.storefront_rounded,
                    context.appColors.primary,
                    null,
                  ),
                  (
                    'Final approvals',
                    _pendingFinal?.toString() ?? '—',
                    Icons.fact_check_outlined,
                    context.appColors.amber,
                    () => widget.onNavigate(2),
                  ),
                ];
                return Column(
                  children: [
                    for (var row = 0; row < cards.length; row += columns)
                      Padding(
                        padding: EdgeInsets.only(
                          bottom:
                              row + columns < cards.length ? AppSpacing.sm : 0,
                        ),
                        child: Row(
                          children: [
                            for (var c = 0; c < columns; c++) ...[
                              if (c > 0) const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: row + c < cards.length
                                    ? _StatCard(
                                        label: cards[row + c].$1,
                                        value: cards[row + c].$2,
                                        icon: cards[row + c].$3,
                                        color: cards[row + c].$4,
                                        onTap: cards[row + c].$5,
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                );
              }),
              const SizedBox(height: AppSpacing.md),
              AppButton(
                label: 'Add LGU admin',
                icon: Icons.person_add_alt_1_rounded,
                variant: ButtonVariant.secondary,
                onTap: _addLguAdmin,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // The overview grid places this inside an Expanded; keep the card itself
    // parent-data free so it can also be used in other rows.
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(height: AppSpacing.sm),
          Text(
            value,
            style: context.text.numeric.copyWith(fontSize: 26, color: color),
          ),
          Text(label, style: context.text.captionMuted),
        ],
      ),
    );
  }
}
