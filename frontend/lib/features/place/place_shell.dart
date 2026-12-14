import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../data/auth_service.dart';
import '../../data/notification_service.dart';
import '../auth/profile_screen.dart';
import 'notifications_screen.dart';
import 'place_claim_screen.dart';
import 'place_list_screen.dart';
import 'place_requests_screen.dart';

/// Home for a Place Owner account.
///
/// A place owner has three jobs: keep the places they own up to date (including
/// the restaurant menu or transient rates), find an existing place to ask for,
/// and follow the status of those requests. Those are the three tabs; the
/// traveler planner and the Admin maintenance screens stay out of reach.
class PlaceShell extends StatefulWidget {
  const PlaceShell({super.key});

  @override
  State<PlaceShell> createState() => _PlaceShellState();
}

class _PlaceShellState extends State<PlaceShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(NotificationStore.instance.load());
    });
  }

  static const _labels = ['My places', 'Find a place', 'Requests'];
  static const _icons = [
    Icons.storefront_rounded,
    Icons.travel_explore_rounded,
    Icons.fact_check_outlined,
  ];

  void _go(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        titleSpacing: AppSpacing.screenH,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Text(
                'oneVenture',
                style: AppType.title.copyWith(
                  color: AppColors.onPrimary,
                  fontSize: 20,
                ),
              ),
            const SizedBox(width: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: AppColors.onPrimary.withValues(alpha: 0.16),
                borderRadius: AppRadius.allPill,
              ),
                child: Text(
                  'PLACE',
                  style: AppType.overline.copyWith(
                    color: AppColors.onPrimary,
                    fontSize: 10,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: NotificationStore.instance,
            builder: (context, _) {
              final unread = NotificationStore.instance.unread;
              return IconButton(
                tooltip: unread == 0
                    ? 'Notifications'
                    : '$unread unread notifications',
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const NotificationsScreen(),
                    ),
                  );
                  unawaited(NotificationStore.instance.refresh());
                },
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text(unread > 9 ? '9+' : '$unread'),
                  child: const Icon(Icons.notifications_none_rounded),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Profile',
            icon: const Icon(Icons.person_outline_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Log out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: AuthService.instance.signOut,
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: IndexedStack(
            index: _index,
            children: [
              PlaceListScreen(onBrowse: () => _go(1)),
              const PlaceClaimScreen(),
              PlaceRequestsScreen(onBrowse: () => _go(1)),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _PlaceNavBar(
        currentIndex: _index,
        labels: _labels,
        icons: _icons,
        onTap: _go,
      ),
    );
  }
}

class _PlaceNavBar extends StatelessWidget {
  final int currentIndex;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onTap;

  const _PlaceNavBar({
    required this.currentIndex,
    required this.labels,
    required this.icons,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.cardBorder)),
      ),
      padding: EdgeInsets.only(
        top: AppSpacing.xs,
        bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.xs,
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Material(
                color: Colors.transparent,
                borderRadius: AppRadius.allMd,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onTap(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm - 2,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icons[i],
                          size: 22,
                          color: i == currentIndex
                              ? AppColors.primary
                              : AppColors.textFaint,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          labels[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.caption.copyWith(
                            fontSize: 10.5,
                            color: i == currentIndex
                                ? AppColors.primary
                                : AppColors.textFaint,
                            fontWeight: i == currentIndex
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
