import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:oneventure/core/widgets/app_card.dart';
import 'package:oneventure/core/widgets/app_chip.dart';
import 'package:oneventure/core/widgets/app_search_field.dart';
import 'package:oneventure/data/app_store.dart';
import 'package:oneventure/features/planner/trip_setup_screen.dart';

/// The Plan-a-trip vehicle picker narrows the ~300-row catalog the same way
/// the Admin's vehicle manager does: body-type chips plus a keyword search.
/// A picked vehicle stays picked even when filters hide its row.
///
/// The test backend derives each vehicle's body-type slug from its name (the
/// way the fake mirrors the real database), so these tests derive their
/// expectations from that same mapping instead of hardcoding model names.
void main() {
  /// A vehicle whose name carries no body-type keyword — under the fake's
  /// name-derived slugs it is a plain sedan/gasoline row.
  bool nameIsPlain(String type) {
    final name = type.toLowerCase();
    return !name.contains('motor') &&
        !name.contains('suv') &&
        !name.contains('van');
  }

  Future<void> openVehicleStep(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: TripSetupScreen()));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Vehicle'), findsOneWidget);
  }

  Future<void> tapChip(WidgetTester tester, String label) async {
    final chip = find.widgetWithText(AppFilterChip, label);
    await tester.ensureVisible(chip);
    // Let the scroll animation land before tapping, or the tap misses.
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pump();
  }

  Future<void> tapVehicleRow(WidgetTester tester, String type) async {
    final row = find.text(type).last; // the card row, not a chip label
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pump();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(
      find.widgetWithText(AppSearchField, 'Search model or fuel type'),
      query,
    );
    await tester.pump();
  }

  testWidgets('body-type chips narrow the vehicle list', (tester) async {
    await AppStore.instance.syncWithServer();
    await openVehicleStep(tester);

    final vehicles = AppStore.instance.vehicles;
    final plain = vehicles.firstWhere((v) => nameIsPlain(v.type));

    // Everything is listed before filtering.
    expect(find.text(plain.type), findsWidgets);
    expect(find.widgetWithText(AppCard, 'Van'), findsOneWidget);

    await tapChip(tester, 'Van');
    expect(find.widgetWithText(AppCard, 'Van'), findsOneWidget);
    expect(find.text(plain.type), findsNothing);
    expect(find.textContaining('vehicles match'), findsOneWidget);

    // All restores the full catalog.
    await tapChip(tester, 'All');
    expect(find.text(plain.type), findsWidgets);
  });

  testWidgets('keyword search narrows by model and fuel type',
      (tester) async {
    await AppStore.instance.syncWithServer();
    await openVehicleStep(tester);

    final vehicles = AppStore.instance.vehicles;
    final plain = vehicles.firstWhere((v) => nameIsPlain(v.type));

    // Fuel keyword: only diesel rows survive.
    await search(tester, 'diesel');
    expect(find.widgetWithText(AppCard, 'Van'), findsOneWidget);
    expect(find.text(plain.type), findsNothing);

    // Model keyword: a model matches by name whatever its body type.
    await search(tester, 'Carnival');
    expect(find.text('KIA Carnival'), findsOneWidget);
    expect(find.text('KIA Carnival Hybrid'), findsOneWidget);
    expect(find.widgetWithText(AppCard, 'Van'), findsNothing);
  });

  testWidgets('a search with no matches shows the empty state, not the list',
      (tester) async {
    await AppStore.instance.syncWithServer();
    await openVehicleStep(tester);

    final vehicles = AppStore.instance.vehicles;
    final plain = vehicles.firstWhere((v) => nameIsPlain(v.type));

    await search(tester, 'airplane');
    expect(find.text('No vehicles match'), findsOneWidget);
    expect(find.text(plain.type), findsNothing);
  });

  testWidgets('the picked vehicle survives filters hiding its row',
      (tester) async {
    await AppStore.instance.syncWithServer();
    await openVehicleStep(tester);

    // Pick the diesel Van, then narrow the picker to motorcycles so the
    // van's row is no longer rendered.
    await tapChip(tester, 'Van');
    await tapVehicleRow(tester, 'Van');
    await tapChip(tester, 'Motorcycle');
    expect(find.widgetWithText(AppCard, 'Van'), findsNothing,
        reason: 'the van row is filtered out');

    // The review step still names the vehicle that was picked.
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Van'), findsOneWidget);
  });
}
