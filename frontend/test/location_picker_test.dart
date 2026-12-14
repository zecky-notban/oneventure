import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/map/location_picker_screen.dart';
import 'package:oneventure/core/map/oneventure_map.dart';
import 'package:oneventure/core/widgets/app_button.dart';

void main() {
  // The native MapLibre surface is a platform view that cannot be built under
  // the test binding, so every picker test stubs it and drives map taps
  // through OneVentureMapState.debugTapAt instead of real gestures.
  setUp(() {
    OneVentureMap.debugSurfaceBuilder = (context) => const SizedBox.expand();
  });
  tearDown(() => OneVentureMap.debugSurfaceBuilder = null);

  testWidgets('confirm stays disabled and out-of-district taps are refused',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: LocationPickerScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tap the map to drop the pin'), findsOneWidget);
    final confirm = find.byKey(const Key('location-confirm'));
    expect(tester.widget<AppButton>(confirm).onTap, isNull);

    // A tap in the ocean off Africa is refused with a hint, not silently.
    tester
        .state<OneVentureMapState>(find.byType(OneVentureMap))
        .debugTapAt(0.5, 0.5);
    await tester.pump();

    expect(find.textContaining('outside the First District'), findsOneWidget);
    expect(tester.widget<AppButton>(confirm).onTap, isNull);
  });

  testWidgets('a map tap drops the pin and confirm returns the coordinates',
      (tester) async {
    PickedLocation? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                picked = await LocationPickerScreen.pick(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    tester
        .state<OneVentureMapState>(find.byType(OneVentureMap))
        .debugTapAt(17.5811, 120.3895);
    await tester.pump();

    expect(find.textContaining('17.58110'), findsOneWidget);
    final confirm = find.byKey(const Key('location-confirm'));
    expect(tester.widget<AppButton>(confirm).onTap, isNotNull);

    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.latitude, closeTo(17.5811, 1e-9));
    expect(picked!.longitude, closeTo(120.3895, 1e-9));
  });

  testWidgets('"My location" pins the one-shot GPS fix', (tester) async {
    PickedLocation? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                picked = await LocationPickerScreen.pick(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The harness mocks geolocator with a fixed Vigan fix (17.5754, 120.3875).
    await tester.tap(find.byKey(const Key('location-use-current')));
    await tester.pumpAndSettle();

    expect(find.textContaining('17.57540'), findsOneWidget);
    expect(find.textContaining('120.38750'), findsOneWidget);

    await tester.tap(find.byKey(const Key('location-confirm')));
    await tester.pumpAndSettle();

    expect(picked!.latitude, closeTo(17.5754, 1e-9));
    expect(picked!.longitude, closeTo(120.3875, 1e-9));
  });

  testWidgets('an existing coordinate starts pinned and frames it',
      (tester) async {
    PickedLocation? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                picked = await LocationPickerScreen.pick(
                  context,
                  latitude: 17.5747,
                  longitude: 120.3869,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Editing never starts from scratch: the recorded pin is already there.
    expect(find.textContaining('17.57470'), findsOneWidget);
    expect(tester.widget<AppButton>(
      find.byKey(const Key('location-confirm')),
    ).onTap, isNotNull);

    await tester.tap(find.byKey(const Key('location-confirm')));
    await tester.pumpAndSettle();
    expect(picked!.latitude, closeTo(17.5747, 1e-9));
  });

  testWidgets('backing out without confirming returns null', (tester) async {
    PickedLocation? picked;
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                picked = await LocationPickerScreen.pick(context);
                completed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Drop a pin, then leave through the app bar instead of confirming.
    tester
        .state<OneVentureMapState>(find.byType(OneVentureMap))
        .debugTapAt(17.5811, 120.3895);
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(completed, isTrue);
    expect(picked, isNull);
  });
}
