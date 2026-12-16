import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';

/// Visual weight of an [AppButton].
enum ButtonVariant {
  /// The single call to action on a screen. Deep teal fill.
  primary,

  /// Supporting action next to a primary. Outlined, teal label.
  secondary,

  /// Low-emphasis action. Text-only.
  ghost,

  /// Irreversible action such as signing out. Coral label on a coral tint.
  destructive,
}

/// The app's button.
///
/// Built on `Material` + `InkWell`, so it gets a splash, a hover state,
/// keyboard focus, and `Semantics(button: true)` for free.
class AppButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final ButtonVariant variant;
  final IconData? icon;

  /// Shows a spinner in place of [icon] and blocks taps.
  final bool busy;

  /// Stretches to the full width of the parent.
  final bool expand;

  final double minHeight;

  /// Shown on long-press. Only worth setting for icon-only buttons.
  final String? tooltip;

  const AppButton({
    super.key,
    required this.label,
    required this.onTap,
    this.variant = ButtonVariant.primary,
    this.icon,
    this.busy = false,
    this.expand = true,
    this.minHeight = kMinTouchTarget,
    this.tooltip,
  });

  /// Compact square icon button, e.g. the wizard steppers.
  ///
  /// Falls back to a disabled appearance when [onTap] is null.
  factory AppButton.icon({
    required IconData icon,
    required VoidCallback? onTap,
    String? tooltip,
    ButtonVariant variant = ButtonVariant.secondary,
  }) {
    return AppButton(
      label: '',
      icon: icon,
      onTap: onTap,
      variant: variant,
      expand: false,
      minHeight: kMinTouchTarget,
      tooltip: tooltip,
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !busy;

    final (Color bg, Color fg, Color? border, List<BoxShadow> shadow) = switch (variant) {
      ButtonVariant.primary => (
          enabled ? context.appColors.primary : context.appColors.surfaceAlt,
          enabled ? context.appColors.onPrimary : context.appColors.textFaint,
          null,
          enabled ? context.appColors.accentGlow : const [],
        ),
      ButtonVariant.secondary => (
          Colors.transparent,
          enabled ? context.appColors.primary : context.appColors.textFaint,
          enabled ? context.appColors.primary : context.appColors.surfaceBorder,
          const [],
        ),
      ButtonVariant.ghost => (
          Colors.transparent,
          enabled ? context.appColors.textSecondary : context.appColors.textFaint,
          null,
          const [],
        ),
      ButtonVariant.destructive => (
          context.appColors.coral.withValues(alpha: 0.10),
          enabled ? context.appColors.coral : context.appColors.textFaint,
          context.appColors.coral.withValues(alpha: enabled ? 0.45 : 0.2),
          const [],
        ),
    };

    final isCircle = !expand && label.isEmpty;

    final content = Row(
      mainAxisSize: isCircle ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy) ...[
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(fg),
            ),
          ),
          if (label.isNotEmpty) const SizedBox(width: AppSpacing.sm),
        ] else if (icon != null) ...[
          Icon(icon, size: 18, color: fg),
          if (label.isNotEmpty) const SizedBox(width: AppSpacing.sm),
        ],
        if (label.isNotEmpty)
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodyStrong.copyWith(color: fg, fontSize: 14.5),
            ),
          ),
      ],
    );

    Widget button = Material(
      color: variant == ButtonVariant.ghost ? Colors.transparent : bg,
      borderRadius: isCircle ? AppRadius.allPill : AppRadius.allMd,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        customBorder: RoundedRectangleBorder(
          borderRadius: isCircle ? AppRadius.allPill : AppRadius.allMd,
          side: border == null ? BorderSide.none : BorderSide(color: border),
        ),
        child: Container(
          constraints: BoxConstraints(minHeight: minHeight),
          padding: isCircle
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          decoration: BoxDecoration(
            borderRadius: isCircle ? AppRadius.allPill : AppRadius.allMd,
            border: border == null ? null : Border.all(color: border),
            boxShadow: shadow,
          ),
          child: Center(child: content),
        ),
      ),
    );

    if (isCircle) {
      button = SizedBox(width: minHeight, height: minHeight, child: button);
    }

    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }

    return expand && !isCircle ? SizedBox(width: double.infinity, child: button) : button;
  }
}
