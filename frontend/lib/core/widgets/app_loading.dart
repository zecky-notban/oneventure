import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';

/// A centred progress indicator with an optional caption.
///
/// Shared so startup and long-running screens show the same loading treatment.
class AppLoading extends StatelessWidget {
  final String? label;
  final double size;

  const AppLoading({super.key, this.label, this.size = 28});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: context.appColors.primary,
            ),
          ),
          if (label != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(label!, style: context.text.caption),
          ],
        ],
      ),
    );
  }
}
