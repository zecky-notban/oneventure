import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';

/// Read-only star row with an optional review count.
///
/// Half stars are drawn when the average sits between two whole values, so a
/// 4.6 average reads as 4½ stars rather than rounding away the detail.
class AppStarRating extends StatelessWidget {
  final double rating;
  final int count;
  final double size;
  final bool showCount;

  const AppStarRating({
    super.key,
    required this.rating,
    this.count = 0,
    this.size = 15,
    this.showCount = true,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = rating.clamp(0, 5).toDouble();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 5; i++)
          Icon(
            clamped >= i + 1
                ? Icons.star_rounded
                : clamped >= i + 0.5
                    ? Icons.star_half_rounded
                    : Icons.star_outline_rounded,
            size: size,
            color: context.appColors.amber,
          ),
        if (showCount) ...[
          const SizedBox(width: AppSpacing.xs + 1),
          Flexible(
            child: Text(
              count > 0
                  ? '${clamped.toStringAsFixed(1)} ($count)'
                  : clamped > 0
                      ? clamped.toStringAsFixed(1)
                      : 'No ratings yet',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.caption.copyWith(
                color: context.appColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Five tappable stars for submitting a rating.
class AppStarInput extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  final double size;

  const AppStarInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var star = 1; star <= 5; star++)
          Semantics(
            button: true,
            label: '$star star${star == 1 ? '' : 's'}',
            selected: star <= value,
            child: InkResponse(
              onTap: () => onChanged(star),
              radius: size * 0.7,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Icon(
                  star <= value
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  size: size,
                  color: star <= value
                      ? context.appColors.amber
                      : context.appColors.surfaceBorder,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
