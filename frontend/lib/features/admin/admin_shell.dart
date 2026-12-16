import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/widgets/adaptive_shell.dart';
import '../../data/auth_service.dart';
import '../auth/profile_screen.dart';
import 'destinations_admin.dart';
import 'admin_overview.dart';
import 'admin_submissions_screen.dart';
import 'place_claims_admin.dart';
import 'vehicles_admin.dart';

/// Separate shell for the Admin account.
///
/// The thesis gives the Admin maintenance jobs — destinations, vehicle
/// reference data, place claims, and the final review stage — so those are the
/// tabs, with an overview in front of them. Navigation adapts to the window:
/// bottom bar on phones, rail on tablets, sidebar on desktop.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  static const _destinations = [
    AdaptiveDestination('Overview', Icons.space_dashboard_rounded),
    AdaptiveDestination('Places', Icons.place_rounded),
    AdaptiveDestination('Review', Icons.fact_check_outlined),
    AdaptiveDestination('Vehicles', Icons.directions_car_rounded),
    AdaptiveDestination('Claims', Icons.handshake_outlined),
  ];

  void _go(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    return AdaptiveShell(
      title: 'oneVenture',
      titleBadge: const AdaptiveRolePill('ADMIN'),
      destinations: _destinations,
      currentIndex: _index,
      onSelect: _go,
      actions: [
        IconButton(
          tooltip: 'Profile',
          icon: const Icon(Icons.person_outline_rounded),
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const ProfileScreen())),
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
          constraints: const BoxConstraints(maxWidth: 1180),
          child: IndexedStack(
            index: _index,
            children: [
              AdminOverview(onNavigate: _go),
              const DestinationsAdmin(),
              const AdminSubmissionsScreen(),
              const VehiclesAdmin(),
              const PlaceClaimsAdmin(),
            ],
          ),
        ),
      ),
    );
  }
}
