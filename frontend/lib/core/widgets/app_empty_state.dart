import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import 'app_card.dart';

/// The app's empty-state block: a quiet icon, a heading, supporting copy, and
/// an optional action.
///
/// Used by the Planner, Explore, and Track so every "nothing here yet"
/// state reads the same.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  /// Smaller icon and body-weight title, for empty panels inside a map or card.
  final bool compact;

  /// Wrap the content in the standard [AppCard].
  final bool card;

  final EdgeInsetsGeometry padding;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.compact = false,
    this.card = true,
    this.padding = const EdgeInsets.all(AppSpacing.xl),
  });

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: compact ? 24 : 36, color: context.appColors.textFaint),
        SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
        Text(
          title,
          textAlign: TextAlign.center,
          style: compact ? context.text.bodyStrong : context.text.heading,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(message, textAlign: TextAlign.center, style: context.text.caption),
        if (action != null) ...[const SizedBox(height: AppSpacing.lg), action!],
      ],
    );

    if (!card) return content;
    return AppCard(padding: padding, child: content);
  }
}
