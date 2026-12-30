import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import 'app_card.dart';

/// Tinted card for a short explanatory note, shared across screens.
class AppInfoNote extends StatelessWidget {
  final IconData icon;
  final String message;

  final Color? color;

  const AppInfoNote({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: context.appColors.surfaceAlt.withValues(alpha: 0.55),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color ?? context.appColors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(message, style: context.text.caption)),
        ],
      ),
    );
  }
}
