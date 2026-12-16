import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/widgets/adaptive_shell.dart';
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
/// Navigation adapts to the window: bottom bar on phones, rail on tablets,
/// sidebar on desktop.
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

  List<AdaptiveDestination> _destinations(int unread) => [
        const AdaptiveDestination('My places', Icons.storefront_rounded),
        const AdaptiveDestination('Find a place', Icons.travel_explore_rounded),
        AdaptiveDestination('Requests', Icons.fact_check_outlined,
            badgeCount: unread),
      ];

  void _go(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NotificationStore.instance,
      builder: (context, _) {
        final unread = NotificationStore.instance.unread;
        return AdaptiveShell(
          title: 'oneVenture',
          titleBadge: const AdaptiveRolePill('PLACE'),
          destinations: _destinations(unread),
          currentIndex: _index,
          onSelect: _go,
          actions: [
            IconButton(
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
        );
      },
    );
  }
}
