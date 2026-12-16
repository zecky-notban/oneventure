import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';

/// Semantic tone for an [AppBadge]. Each maps to a colour that carries meaning
/// rather than decoration.
enum BadgeTone {
  /// Categories, counts, neutral metadata.
  neutral,

  /// The single interactive colour. Use for the active/selected thing.
  accent,

  /// Heritage and ratings.
  warning,

  /// Completion.
  success,

  /// Restaurants and food.
  food,
}

/// A small tinted pill used for categories, status, and completion markers.
class AppBadge extends StatelessWidget {
  final String label;
  final BadgeTone tone;
  final IconData? icon;

  const AppBadge({
    super.key,
    required this.label,
    this.tone = BadgeTone.neutral,
    this.icon,
  });

  Color _colorOf(AppColors palette) => switch (tone) {
        BadgeTone.neutral => palette.textSecondary,
        BadgeTone.accent => palette.primary,
        BadgeTone.warning => palette.amber,
        BadgeTone.success => palette.green,
        BadgeTone.food => palette.coral,
      };

  @override
  Widget build(BuildContext context) {
    final color = _colorOf(context.appColors);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: icon == null ? AppSpacing.sm : AppSpacing.sm - 2,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.allPill,
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.caption.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact status dot plus label, e.g. the GPS status indicator.
class StatusDot extends StatelessWidget {
  final String label;
  final Color color;

  const StatusDot({
    super.key,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: AppSpacing.xs + 2),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.caption.copyWith(
              color: context.appColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }
}
