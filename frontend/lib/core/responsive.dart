import 'package:flutter/material.dart';

import 'theme/app_spacing.dart';

/// Width breakpoints driven by available width, never platform detection.
abstract final class AppBreakpoints {
  /// Below this: single-column, bottom-nav layout.
  static const double compact = 600;

  /// At or above this: multi-column layout with labelled sidebar.
  static const double expanded = 1024;
}

enum WindowSize { compact, medium, expanded }

WindowSize windowSizeForWidth(double width) {
  if (width >= AppBreakpoints.expanded) return WindowSize.expanded;
  if (width >= AppBreakpoints.compact) return WindowSize.medium;
  return WindowSize.compact;
}

extension WindowSizeContext on BuildContext {
  /// Tracked with MediaQuery so resizes only rebuild listeners that need it.
  WindowSize get windowSize =>
      windowSizeForWidth(MediaQuery.sizeOf(this).width);

  bool get isCompact => windowSize == WindowSize.compact;

  bool get isMediumOrWider => windowSize != WindowSize.compact;

  bool get isExpanded => windowSize == WindowSize.expanded;
}

/// Rebuilds [builder] when the window crosses a breakpoint; prefer
/// [WindowSizeContext.windowSize] when the subtree already rebuilds anyway.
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

/// Width ceilings for content that must not stretch on wide windows.
abstract final class ContentWidth {
  static const double reading = AppSpacing.readingWidth;

  static const double workspace = 1180;

  static const double wide = 1400;

  static const double form = 560;

  static const double editor = 880;
}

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

/// Centres a [contentWidth] column for screens using ListView padding instead
/// of [ContentClamp]; falls back to the standard gutter below that width.
double centeredGutter(
  BuildContext context, {
  double contentWidth = ContentWidth.editor,
}) {
  final width = MediaQuery.sizeOf(context).width;
  return width > contentWidth ? (width - contentWidth) / 2 : AppSpacing.screenH;
}
