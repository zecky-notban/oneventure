import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';

/// The title block at the top of a screen.
class AppPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;

  /// Optional trailing control.
  final Widget? trailing;

  const AppPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: context.text.display),
        if (subtitle != null) ...[
          const SizedBox(height: AppSpacing.xs + 2),
          Text(subtitle!, style: context.text.label),
        ],
      ],
    );

    if (trailing == null) return heading;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: heading),
        const SizedBox(width: AppSpacing.md),
        trailing!,
      ],
    );
  }
}

/// The smaller title block used by pushed routes and wizard steps.
class AppSubpageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;

  const AppSubpageHeader({
    super.key,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.text.title),
        if (subtitle != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(subtitle!, style: context.text.label),
        ],
      ],
    );
  }
}

/// Standard horizontal page gutter, so every screen lines up on the same axis.
class PageGutter extends StatelessWidget {
  final Widget child;
  const PageGutter({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenH),
        child: child,
      );
}

/// A small eyebrow label used above page titles.
class AppEyebrow extends StatelessWidget {
  final String text;
  const AppEyebrow(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: context.text.overline.copyWith(color: context.appColors.primary),
    );
  }
}
