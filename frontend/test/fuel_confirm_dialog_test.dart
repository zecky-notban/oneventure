import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartour/data/pending_arrival.dart';
import 'package:smartour/features/track/fuel_confirm_dialog.dart';

PendingFuelConfirmation _pending() => PendingFuelConfirmation(
      clientSegmentId: '2a5c9c1e-0000-4000-8000-000000000001',
      segmentId: 42,
      tripId: 7,
      destinationId: 3,
      vehicleId: 11,
      stopName: 'Vigan Cathedral',
      stopIndex: 0,
      sequenceNo: 1,
      startLat: 17.5747,
      startLon: 120.3869,
      endLat: 17.5891,
      endLon: 120.3897,
      plannedDistanceKm: 2.4,
      distanceKm: 10.6,
      efficiencyKmPerL: 12.5,
      estimatedFuelL: 0.85,
      accuracyM: 8,
      arrivedAt: DateTime.utc(2026, 11, 30, 8, 15),
      saved: true,
    );

Widget _host(FuelConfirmSubmit onSubmit) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => FuelConfirmDialog(
                  pending: _pending(),
                  onSubmit: onSubmit,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows only the fuel estimate and rates it close',
      (tester) async {
    String? feedback;
    var calls = 0;
    await tester.pumpWidget(_host((f) async {
      calls += 1;
      feedback = f;
      return null;
    }));
    await _open(tester);

    expect(find.text('Destination Reached!'), findsOneWidget);
    expect(find.text('Vigan Cathedral'), findsOneWidget);
    expect(find.textContaining('0.85'), findsOneWidget);
    expect(find.textContaining('not a measured fill-up'), findsOneWidget);
    // Distance and vehicle efficiency are no longer part of the prompt.
    expect(find.textContaining('10.6'), findsNothing);
    expect(find.textContaining('12.5'), findsNothing);
    expect(find.text('TOO LOW'), findsOneWidget);
    expect(find.text('TOO MUCH'), findsOneWidget);

    await tester.tap(find.text('CLOSE'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(feedback, 'close');
    expect(find.text('Destination Reached!'), findsNothing);
  });

  testWidgets('rates the estimate as too low or too much', (tester) async {
    final answers = <String>[];
    await tester.pumpWidget(_host((f) async {
      answers.add(f);
      return null;
    }));

    await _open(tester);
    await tester.tap(find.text('TOO LOW'));
    await tester.pumpAndSettle();
    expect(answers, ['too_low']);

    await _open(tester);
    await tester.tap(find.text('TOO MUCH'));
    await tester.pumpAndSettle();
    expect(answers, ['too_low', 'too_much']);
  });

  testWidgets('a server refusal keeps the dialog open with the reason',
      (tester) async {
    await tester.pumpWidget(_host((f) async => 'Already confirmed.'));
    await _open(tester);

    await tester.tap(find.text('CLOSE'));
    await tester.pumpAndSettle();

    expect(find.text('Destination Reached!'), findsOneWidget);
    expect(find.text('Already confirmed.'), findsOneWidget);
  });
}
