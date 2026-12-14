import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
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
/// tabs, with an overview in front of them.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  static const _labels = ['Overview', 'Places', 'Review', 'Vehicles', 'Claims'];
  static const _icons = [
    Icons.space_dashboard_rounded,
    Icons.place_rounded,
    Icons.fact_check_outlined,
    Icons.directions_car_rounded,
    Icons.handshake_outlined,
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
                  'ADMIN',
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
      ),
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
      bottomNavigationBar: _AdminNavBar(
        currentIndex: _index,
        labels: _labels,
        icons: _icons,
        onTap: _go,
      ),
    );
  }
}

class _AdminNavBar extends StatelessWidget {
  final int currentIndex;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onTap;

  const _AdminNavBar({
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
