import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/widgets/adaptive_shell.dart';
import '../../data/auth_service.dart';
import '../admin/place_claims_admin.dart';
import '../auth/profile_screen.dart';
import '../lgu/lgu_review_screen.dart';
import 'station_list_screen.dart';

/// Home for an LGU Admin account.
///
/// The municipal office keeps the gas stations in its town up to date, reviews
/// the places submitted inside that municipality, and accepts ownership claims
/// before they reach the super admin. Those are the three tabs. They never see
/// the traveler planner or the Admin screens. Navigation adapts to the window:
/// bottom bar on phones, rail on tablets, sidebar on desktop.
class LguShell extends StatefulWidget {
  const LguShell({super.key});

  @override
  State<LguShell> createState() => _LguShellState();
}

class _LguShellState extends State<LguShell> {
  int _index = 0;

  static const _destinations = [
    AdaptiveDestination('Stations', Icons.local_gas_station_rounded),
    AdaptiveDestination('Review', Icons.fact_check_outlined),
    AdaptiveDestination('Claims', Icons.handshake_outlined),
  ];

  void _go(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    return AdaptiveShell(
      title: 'oneVenture',
      titleBadge: const AdaptiveRolePill('LGU'),
      destinations: _destinations,
      currentIndex: _index,
      onSelect: _go,
      actions: [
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
            children: const [
              StationListScreen(),
              LguReviewScreen(),
              PlaceClaimsAdmin(),
            ],
          ),
        ),
      ),
    );
  }
}
