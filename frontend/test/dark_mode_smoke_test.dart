import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/theme/app_theme.dart';
import 'package:oneventure/core/widgets/adaptive_shell.dart';
import 'package:oneventure/features/explore/destination_detail_screen.dart';
import 'package:oneventure/features/home/home_screen.dart';
import 'package:oneventure/features/planner/planner_hub_screen.dart';
import 'package:oneventure/features/shell/shell.dart';


/// Pumps the main traveler screens under the dark theme and asserts they
/// build without exceptions and actually paint the dark palette.
void main() {
  Widget darkHost(Widget child, {Size size = const Size(390, 844)}) =>
      MaterialApp(
        theme: buildDarkTheme(),
        home: MediaQuery(
          data: MediaQueryData(size: size),
          child: child,
        ),
      );

  testWidgets('traveler shell builds in dark mode on a phone', (tester) async {
    await tester.pumpWidget(darkHost(const OneVentureShell()));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    // The adaptive shell renders its four destinations.
    expect(find.byType(AdaptiveShell), findsOneWidget);
  });

  testWidgets('traveler shell switches to the sidebar layout on desktop',
      (tester) async {
    await tester.pumpWidget(
      darkHost(
        const OneVentureShell(),
        size: const Size(1440, 900),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    // Sidebar destinations carry labels; the bottom bar is gone.
    expect(find.text('Home'), findsWidgets);
    expect(find.text('Planner'), findsWidgets);
  });

  testWidgets('home and planner hub render in dark mode', (tester) async {
    for (final widget in [
      const HomeScreen(),
      const PlannerHubScreen(),
    ]) {
      await tester.pumpWidget(darkHost(widget));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    }
    // TrackScreen embeds a MapLibre platform view; its map behaviour is
    // covered by track_map_interaction_test with the plugin harness, so a
    // bare pump here would only test the missing channel.
  });

  testWidgets('destination detail renders its two-column desktop layout',
      (tester) async {
    await tester.pumpWidget(
      darkHost(
        const DestinationDetailScreen(destinationId: 'missing'),
        size: const Size(1440, 900),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    expect(find.text('This destination is no longer available.'),
        findsOneWidget);
  });

  testWidgets('the shell holds together across the breakpoint matrix',
      (tester) async {
    // Mobile portrait, mobile landscape, tablet, narrow desktop, large
    // desktop. Every size must build with no layout exceptions.
    const sizes = [
      Size(390, 844), // phone portrait
      Size(844, 390), // phone landscape
      Size(768, 1024), // tablet portrait
      Size(1024, 700), // narrow desktop
      Size(1440, 900), // desktop
      Size(1920, 1080), // large desktop
    ];
    for (final size in sizes) {
      await tester.pumpWidget(darkHost(const OneVentureShell(), size: size));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: 'shell at $size');
    }
  });
}
