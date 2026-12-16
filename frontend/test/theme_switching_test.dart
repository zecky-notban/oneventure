import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/theme/app_colors.dart';
import 'package:oneventure/core/theme/app_theme.dart';
import 'package:oneventure/core/theme/theme_controller.dart';
import 'package:oneventure/core/widgets/app_theme_selector.dart';

Widget _host(ThemeMode mode) => MaterialApp(
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: mode,
      home: Scaffold(
        body: AppThemeSelector(),
      ),
    );

void main() {
  setUp(() {
    ThemeController.instance.setModeForTest(ThemeMode.system);
  });

  testWidgets('tapping Dark flips the scaffold background immediately',
      (tester) async {
    ThemeMode mode = ThemeMode.light;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => _host(mode),
      ),
    );

    final lightBackground =
        Theme.of(tester.element(find.byType(AppThemeSelector)))
            .scaffoldBackgroundColor;
    expect(lightBackground, const AppColors.light().background);

    // Simulate the controller notifying MaterialApp: flip the mode the way
    // OneVentureApp does, then re-pump.
    await tester.tap(find.text('Dark'));
    await tester.pump();
    mode = ThemeController.instance.mode;
    expect(mode, ThemeMode.dark);

    await tester.pumpWidget(_host(mode));
    await tester.pump();

    final darkBackground =
        Theme.of(tester.element(find.byType(AppThemeSelector)))
            .scaffoldBackgroundColor;
    expect(darkBackground, const AppColors.dark().background);
  });

  testWidgets('System follows the platform brightness', (tester) async {
    // MaterialApp resolves ThemeMode.system against the platform dispatcher,
    // not an ambient MediaQuery, so drive that directly. Each brightness gets
    // a freshly keyed tree — the way the app actually re-resolves on launch.
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpWidget(
      KeyedSubtree(key: UniqueKey(), child: _host(ThemeMode.system)),
    );
    expect(
      Theme.of(tester.element(find.byType(AppThemeSelector))).brightness,
      Brightness.dark,
    );

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(
      KeyedSubtree(key: UniqueKey(), child: _host(ThemeMode.system)),
    );
    expect(
      Theme.of(tester.element(find.byType(AppThemeSelector))).brightness,
      Brightness.light,
    );
  });

  testWidgets('selection is visible in the control', (tester) async {
    ThemeController.instance.setModeForTest(ThemeMode.dark);
    await tester.pumpWidget(_host(ThemeMode.dark));
    expect(find.text('Always dark'), findsOneWidget);
    expect(find.text('Following your device setting'), findsNothing);

    ThemeController.instance.setModeForTest(ThemeMode.system);
    await tester.pumpWidget(_host(ThemeMode.system));
    await tester.pump();
    expect(find.text('Following your device setting'), findsOneWidget);
  });
}
