import 'package:flutter/material.dart';

import '../responsive.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';

/// One destination of an [AdaptiveShell]: label, icon, and an optional badge
/// count rendered as a dot (rail) or a label (bottom bar / sidebar).
class AdaptiveDestination {
  final String label;
  final IconData icon;
  final int? badgeCount;

  const AdaptiveDestination(this.label, this.icon, {this.badgeCount});
}

/// Hosts a role's tabbed workspace and adapts its navigation to the window:
///
/// * compact (phone): floating bottom bar — the thumb-friendly pattern.
/// * medium (tablet): [NavigationRail] with labels, body beside it.
/// * expanded (desktop): labelled sidebar with section header, body beside it.
///
/// The bar/rail/sidebar all drive the same [onSelect], and the [body] (usually
/// an `IndexedStack`) is identical at every width, so state survives resizes.
class AdaptiveShell extends StatelessWidget {
  final String title;
  final Widget? titleBadge;
  final List<AdaptiveDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final Widget body;

  /// Leading actions in the app bar (notifications, profile, logout). On the
  /// expanded sidebar they render under the destinations instead, where a
  /// mouse reaches them without travelling to the window's far edge.
  final List<Widget> actions;

  /// Whether the shell draws its own app bar. Role workspaces (Admin, Place,
  /// LGU) do; the traveler shell hides it because its screens render their
  /// own page headers.
  final bool showAppBar;

  const AdaptiveShell({
    super.key,
    required this.title,
    this.titleBadge,
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
    required this.body,
    this.actions = const [],
    this.showAppBar = true,
  });

  @override
  Widget build(BuildContext context) {
    final size = context.windowSize;
    // On the expanded sidebar the title and actions live in the rail itself,
    // so the app bar would duplicate them.
    final appBarVisible = showAppBar && size != WindowSize.expanded;
    return Scaffold(
      extendBody: size == WindowSize.compact,
      body: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (size == WindowSize.expanded)
              SafeArea(
                top: true,
                bottom: false,
                child: _Sidebar(
                  title: title,
                  titleBadge: titleBadge,
                  destinations: destinations,
                  currentIndex: currentIndex,
                  onSelect: onSelect,
                  actions: actions,
                ),
              ),
            if (size == WindowSize.medium)
              SafeArea(
                top: true,
                bottom: false,
                child: _NavRail(
                  destinations: destinations,
                  currentIndex: currentIndex,
                  onSelect: onSelect,
                ),
              ),
            Expanded(
              child: Column(
                children: [
                  if (appBarVisible)
                    _ShellAppBar(
                      title: title,
                      titleBadge: titleBadge,
                      actions: actions,
                    ),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: size == WindowSize.compact
          ? _BottomBar(
              destinations: destinations,
              currentIndex: currentIndex,
              onSelect: onSelect,
            )
          : null,
    );
  }
}

/// The shell's app bar: title plus the role's actions.
class _ShellAppBar extends StatelessWidget {
  final String title;
  final Widget? titleBadge;
  final List<Widget> actions;

  const _ShellAppBar({
    required this.title,
    this.titleBadge,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return AppBar(
      automaticallyImplyLeading: false,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (titleBadge != null) ...[
            const SizedBox(width: AppSpacing.sm),
            titleBadge!,
          ],
        ],
      ),
      actions: actions,
    );
  }
}

/// Phone navigation: the floating pill bar, unchanged from the original shell.
class _BottomBar extends StatelessWidget {
  final List<AdaptiveDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  const _BottomBar({
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
  });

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
        color: context.appColors.surface,
        borderRadius: AppRadius.allLg,
        border: Border.all(color: context.appColors.cardBorder),
        boxShadow: context.appColors.shadowHigh,
      ),
      child: Row(
        children: [
          for (var i = 0; i < destinations.length; i++)
            Expanded(
              child: _BarTile(
                destination: destinations[i],
                active: i == currentIndex,
                onTap: () => onSelect(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _BarTile extends StatelessWidget {
  final AdaptiveDestination destination;
  final bool active;
  final VoidCallback onTap;

  const _BarTile({
    required this.destination,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? context.appColors.onPrimary : context.appColors.textFaint;
    return Material(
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
            color: active ? context.appColors.primary : Colors.transparent,
            borderRadius: AppRadius.allMd,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _BadgeIcon(
                icon: destination.icon,
                size: 22,
                color: color,
                count: destination.badgeCount,
                countColor: active
                    ? context.appColors.onPrimary
                    : context.appColors.primary,
              ),
              const SizedBox(height: 3),
              Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.caption.copyWith(
                  color: color,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tablet navigation: icon-plus-label rail, always visible.
class _NavRail extends StatelessWidget {
  final List<AdaptiveDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  const _NavRail({
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return NavigationRail(
      selectedIndex: currentIndex,
      onDestinationSelected: onSelect,
      labelType: NavigationRailLabelType.all,
      leading: const SizedBox(height: AppSpacing.sm),
      destinations: [
        for (var i = 0; i < destinations.length; i++)
          NavigationRailDestination(
            icon: _BadgeIcon(
              icon: destinations[i].icon,
              size: 22,
              color: i == currentIndex
                  ? context.appColors.primary
                  : context.appColors.textFaint,
              count: destinations[i].badgeCount,
              countColor: context.appColors.primary,
            ),
            selectedIcon: _BadgeIcon(
              icon: destinations[i].icon,
              size: 22,
              color: context.appColors.onPrimary,
              count: destinations[i].badgeCount,
              countColor: context.appColors.onPrimary,
            ),
            label: Text(destinations[i].label),
          ),
      ],
    );
  }
}

/// Desktop navigation: persistent sidebar with a labelled header, tile
/// destinations with hover states, and the role's account actions pinned to
/// the bottom where a pointer reaches them easily.
class _Sidebar extends StatelessWidget {
  final String title;
  final Widget? titleBadge;
  final List<AdaptiveDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final List<Widget> actions;

  const _Sidebar({
    required this.title,
    this.titleBadge,
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 248,
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        0,
        AppSpacing.md,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: AppRadius.allLg,
        border: Border.all(color: context.appColors.cardBorder),
        boxShadow: context.appColors.shadowLow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.heading.copyWith(
                      fontFamily: AppType.displayFamily,
                      fontSize: 19,
                    ),
                  ),
                ),
                if (titleBadge != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  titleBadge!,
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          for (var i = 0; i < destinations.length; i++)
            _SideTile(
              destination: destinations[i],
              active: i == currentIndex,
              onTap: () => onSelect(i),
            ),
          const Spacer(),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(),
                  ...actions,
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SideTile extends StatelessWidget {
  final AdaptiveDestination destination;
  final bool active;
  final VoidCallback onTap;

  const _SideTile({
    required this.destination,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? context.appColors.primary : context.appColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: active
            ? context.appColors.surfaceAlt
            : Colors.transparent,
        borderRadius: AppRadius.allMd,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.allMd,
          child: Tooltip(
            message: destination.label,
            waitDuration: const Duration(milliseconds: 600),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm + 2,
              ),
              child: Row(
                children: [
                  _BadgeIcon(
                    icon: destination.icon,
                    size: 21,
                    color: active ? context.appColors.primary : context.appColors.textFaint,
                    count: destination.badgeCount,
                    countColor: context.appColors.primary,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong.copyWith(
                        fontSize: 13.5,
                        color: color,
                      ),
                    ),
                  ),
                  if (active)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: context.appColors.primary,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The role tag next to a shell title (e.g. "ADMIN"). Tinted to read on both
/// the standard app bar and the expanded sidebar.
class AdaptiveRolePill extends StatelessWidget {
  final String label;

  const AdaptiveRolePill(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: context.appColors.surfaceAlt,
        borderRadius: AppRadius.allPill,
      ),
      child: Text(
        label,
        style: context.text.overline.copyWith(
          color: context.appColors.primary,
          fontSize: 10,
        ),
      ),
    );
  }
}

/// An icon with an optional count badge; shared by every nav surface.
class _BadgeIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color color;
  final int? count;
  final Color countColor;

  const _BadgeIcon({
    required this.icon,
    required this.size,
    required this.color,
    this.count,
    required this.countColor,
  });

  @override
  Widget build(BuildContext context) {
    final hasCount = count != null && count! > 0;
    final iconWidget = Icon(icon, size: size, color: color);
    if (!hasCount) return iconWidget;
    return Badge(
      isLabelVisible: true,
      backgroundColor: countColor,
      smallSize: size * 0.38,
      child: iconWidget,
    );
  }
}
