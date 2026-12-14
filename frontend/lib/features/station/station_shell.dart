import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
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
/// the traveler planner or the Admin screens.
class LguShell extends StatefulWidget {
  const LguShell({super.key});

  @override
  State<LguShell> createState() => _LguShellState();
}

class _LguShellState extends State<LguShell> {
  int _index = 0;

  static const _labels = ['Stations', 'Review', 'Claims'];
  static const _icons = [
    Icons.local_gas_station_rounded,
    Icons.fact_check_outlined,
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
                  'LGU',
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
            children: const [
              StationListScreen(),
              LguReviewScreen(),
              PlaceClaimsAdmin(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _LguNavBar(
        currentIndex: _index,
        labels: _labels,
        icons: _icons,
        onTap: _go,
      ),
    );
  }
}

class _LguNavBar extends StatelessWidget {
  final int currentIndex;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onTap;

  const _LguNavBar({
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
