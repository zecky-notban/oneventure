import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import '../theme/theme_controller.dart';
import 'app_card.dart';
import 'app_chip.dart';

/// Appearance setting backed by [ThemeController], which persists the choice.
class AppThemeSelector extends StatelessWidget {
  const AppThemeSelector({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        final mode = ThemeController.instance.mode;
        return AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Appearance', style: context.text.heading),
              const SizedBox(height: AppSpacing.xs),
              Text(
                mode == ThemeMode.system
                    ? 'Following your device setting'
                    : 'Always ${mode.name}',
                style: context.text.captionMuted,
              ),
              const SizedBox(height: AppSpacing.md),
              AppSegmented(
                segments: [
                  AppSegment(
                    label: 'System',
                    icon: Icons.brightness_auto_rounded,
                    active: mode == ThemeMode.system,
                    onTap: () =>
                        ThemeController.instance.setMode(ThemeMode.system),
                  ),
                  AppSegment(
                    label: 'Light',
                    icon: Icons.light_mode_rounded,
                    active: mode == ThemeMode.light,
                    onTap: () =>
                        ThemeController.instance.setMode(ThemeMode.light),
                  ),
                  AppSegment(
                    label: 'Dark',
                    icon: Icons.dark_mode_rounded,
                    active: mode == ThemeMode.dark,
                    onTap: () =>
                        ThemeController.instance.setMode(ThemeMode.dark),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
