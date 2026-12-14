import 'package:flutter/material.dart';

import '../../core/app_nav.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../explore/explore_screen.dart';
import '../home/home_screen.dart';
import '../planner/planner_hub_screen.dart';
import '../track/track_screen.dart';

/// One bottom-nav destination with its icon and label.
class _NavTarget {
  final String label;
  final IconData icon;
  const _NavTarget(this.label, this.icon);
}

/// Tab bodies, in nav order.
const _screens = <Widget>[
  HomeScreen(),
  ExploreScreen(),
  TrackScreen(),
  PlannerHubScreen(),
];

const _navTargets = [
  _NavTarget('Home', Icons.home_rounded),
  _NavTarget('Explore', Icons.explore_rounded),
  _NavTarget('Track', Icons.near_me_rounded),
  _NavTarget('Planner', Icons.travel_explore_rounded),
];

/// Hosts the four traveler tabs and the floating nav bar.
class OneVentureShell extends StatefulWidget {
  const OneVentureShell({super.key});

  @override
  State<OneVentureShell> createState() => _OneVentureShellState();
}

/// Built once, on first activation, then kept for the life of the app.
///
/// Two tabs contain a `MapLibreMap`, and a MapLibre map is a native view
/// running its own render loop. Deferring the build until the tab is first
/// opened keeps the cost to the map the user is actually looking at.
class _LazyTab extends StatefulWidget {
  final bool built;
  final Widget Function() builder;

  const _LazyTab({
    super.key,
    required this.built,
    required this.builder,
  });

  @override
  State<_LazyTab> createState() => _LazyTabState();
}

class _LazyTabState extends State<_LazyTab> {
  @override
  Widget build(BuildContext context) {
    if (!widget.built) {
      return const SizedBox.expand();
    }
    return widget.builder();
  }
}

class _OneVentureShellState extends State<OneVentureShell> {
  /// Tabs the user has actually opened.
  final Set<int> _visited = {0};

  @override
  void initState() {
    super.initState();
    AppNav.instance.addListener(_onNavChanged);
  }

  @override
  void dispose() {
    AppNav.instance.removeListener(_onNavChanged);
    super.dispose();
  }

  void _onNavChanged() => setState(() => _visited.add(AppNav.instance.index));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: AppNav.instance.index,
        children: [
          for (var i = 0; i < _screens.length; i++)
            _LazyTab(
              key: ValueKey('tab-$i'),
              built: _visited.contains(i),
              // Explore uses the full width for its responsive grid. The other
              // phone-first tabs keep a comfortable reading column instead of
              // stretching their cards across a monitor.
              builder: () => i == 1
                  ? _screens[i]
                  : Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSpacing.readingWidth,
                        ),
                        child: _screens[i],
                      ),
                    ),
            ),
        ],
      ),
      bottomNavigationBar: _OneVentureNavBar(
        currentIndex: AppNav.instance.index,
        onTap: AppNav.instance.go,
      ),
    );
  }
}

/// Fixed four-tab bar with a warm surface and a teal selected pill.
class _OneVentureNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const _OneVentureNavBar({required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Container(
      margin: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.sm + bottomInset * 0.4,
      ),
      padding: const EdgeInsets.all(AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.allLg,
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: AppColors.shadowHigh,
      ),
      child: Row(
        children: [
          for (var i = 0; i < _navTargets.length; i++)
            _NavTab(
              target: _navTargets[i],
              active: i == currentIndex,
              onTap: () => onTap(i),
            ),
        ],
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  final _NavTarget target;
  final bool active;
  final VoidCallback onTap;

  const _NavTab({required this.target, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.onPrimary : AppColors.textFaint;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        borderRadius: AppRadius.allMd,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AnimatedContainer(
            duration: AppDuration.fast,
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            decoration: BoxDecoration(
              color: active ? AppColors.primary : Colors.transparent,
              borderRadius: AppRadius.allMd,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(target.icon, size: 22, color: color),
                const SizedBox(height: 3),
                Text(
                  target.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.caption.copyWith(
                    color: color,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
