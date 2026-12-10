import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import 'app_card.dart';

/// A tinted card holding a short explanatory note.
///
/// Used across Admin and the destination detail screen so supporting copy sits
/// in the same visual container everywhere instead of being rebuilt per screen.
class AppInfoNote extends StatelessWidget {
  final IconData icon;
  final String message;
  final Color color;

  const AppInfoNote({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
    this.color = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.surfaceAlt.withValues(alpha: 0.55),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(message, style: AppType.caption)),
        ],
      ),
    );
  }
}
