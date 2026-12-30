import 'package:flutter/material.dart';

import '../../core/app_nav.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/adaptive_shell.dart';
import '../explore/explore_screen.dart';
import '../home/home_screen.dart';
import '../planner/planner_hub_screen.dart';
import '../track/track_screen.dart';

const _screens = <Widget>[
  HomeScreen(),
  ExploreScreen(),
  TrackScreen(),
  PlannerHubScreen(),
];

const _navTargets = [
  AdaptiveDestination('Home', Icons.home_rounded),
  AdaptiveDestination('Explore', Icons.explore_rounded),
  AdaptiveDestination('Track', Icons.near_me_rounded),
  AdaptiveDestination('Planner', Icons.travel_explore_rounded),
];

class OneVentureShell extends StatefulWidget {
  const OneVentureShell({super.key});

  @override
  State<OneVentureShell> createState() => _OneVentureShellState();
}

/// Defers building map-backed tabs until first opened to avoid their native render loops.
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
    return AdaptiveShell(
      title: 'oneVenture',
      destinations: _navTargets,
      currentIndex: AppNav.instance.index,
      onSelect: AppNav.instance.go,
      showAppBar: false,
      // Explore manages its own grid width; other tabs clamp to a reading column.
      body: IndexedStack(
        index: AppNav.instance.index,
        children: [
          for (var i = 0; i < _screens.length; i++)
            _LazyTab(
              key: ValueKey('tab-$i'),
              built: _visited.contains(i),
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
    );
  }
}
