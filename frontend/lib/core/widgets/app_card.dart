import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';

/// The app's standard container: a warm white panel with a hairline border and
/// restrained elevation.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final List<BoxShadow>? boxShadow;
  final double radius;

  /// Clips children to the rounded border.
  final bool clip;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.color,
    this.borderColor,
    this.boxShadow,
    this.radius = AppRadius.lg,
    this.clip = false,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: borderColor ?? context.appColors.cardBorder),
    );
    final decoration = BoxDecoration(
      color: color ?? context.appColors.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.fromBorderSide(shape.side),
      boxShadow: boxShadow,
    );

    if (onTap == null) {
      return Container(
        decoration: decoration,
        clipBehavior: clip ? Clip.antiAlias : Clip.none,
        padding: padding,
        child: child,
      );
    }

    return Material(
      color: decoration.color,
      shape: shape,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A section title with an optional trailing text action.
class AppSectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AppSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            style: context.text.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionLabel!,
              style: context.text.labelIn(context.appColors.primary)
                  .copyWith(fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }
}
