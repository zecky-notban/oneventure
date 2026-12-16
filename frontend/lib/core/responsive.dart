import 'package:flutter/material.dart';

import 'theme/app_spacing.dart';

/// Window-width breakpoints, matching the app's three layout classes.
///
/// Layout is decided by available width — never by platform detection — so a
/// narrow desktop window gets the phone layout and a tablet in landscape gets
/// the desktop one.
abstract final class AppBreakpoints {
  /// Below this a single-column, bottom-nav layout.
  static const double compact = 600;

  /// At or above this, the full multi-column layout with a labelled sidebar.
  /// Between [compact] and this is the tablet range: rail navigation, larger
  /// grids, two-column forms where they fit.
  static const double expanded = 1024;
}

/// The three responsive classes a window can fall into.
enum WindowSize { compact, medium, expanded }

/// The responsive class for a width in logical pixels.
WindowSize windowSizeForWidth(double width) {
  if (width >= AppBreakpoints.expanded) return WindowSize.expanded;
  if (width >= AppBreakpoints.compact) return WindowSize.medium;
  return WindowSize.compact;
}

extension WindowSizeContext on BuildContext {
  /// The current window's responsive class, tracked with MediaQuery so a
  /// browser or desktop resize rebuilds only the listeners that need it.
  WindowSize get windowSize =>
      windowSizeForWidth(MediaQuery.sizeOf(this).width);

  /// True in the phone layout (< 600 px).
  bool get isCompact => windowSize == WindowSize.compact;

  /// True in the tablet layout (600–1023 px) or wider.
  bool get isMediumOrWider => windowSize != WindowSize.compact;

  /// True in the desktop layout (>= 1024 px).
  bool get isExpanded => windowSize == WindowSize.expanded;
}

/// Rebuilds [builder] whenever the window crosses a breakpoint.
///
/// Prefer reading [WindowSizeContext.windowSize] inside an existing build when
/// the whole subtree rebuilds anyway; use this when a screen should switch
/// between structurally different layouts without extra rebuild pressure.
class ResponsiveBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, WindowSize size) builder;

  const ResponsiveBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          builder(context, windowSizeForWidth(constraints.maxWidth)),
    );
  }
}

/// Comfortable width ceilings for content that must not stretch on wide
/// windows. Screens wrap their scrollable bodies in these so phone-first
/// layouts stay readable on a desktop without a global frame cap.
abstract final class ContentWidth {
  /// Long-form reading columns: Home, Planner tools, Track details.
  static const double reading = AppSpacing.readingWidth; // 760

  /// Dashboards and admin workspace bodies.
  static const double workspace = 1180;

  /// Wide two-column workspaces (map + panel splits).
  static const double wide = 1400;

  /// Centered forms (login, signup, profile).
  static const double form = 560;

  /// Multi-section listing editors (place, station) that benefit from the
  /// extra width for two-column sections.
  static const double editor = 880;
}

/// Centres [child] with a maximum width, keeping it flush when the window is
/// narrower than [maxWidth].
class ContentClamp extends StatelessWidget {
  final double maxWidth;
  final Widget child;

  const ContentClamp({
    super.key,
    required this.maxWidth,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Horizontal gutter that centres a [contentWidth]-wide column in the window.
///
/// For screens that lay out with symmetric ListView padding instead of a
/// clamp; below the target width it falls back to the standard screen gutter.
double centeredGutter(
  BuildContext context, {
  double contentWidth = ContentWidth.editor,
}) {
  final width = MediaQuery.sizeOf(context).width;
  return width > contentWidth ? (width - contentWidth) / 2 : AppSpacing.screenH;
}
