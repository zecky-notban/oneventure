import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/widgets/loading_screen.dart';

void main() {
  testWidgets('the splash draws the oneVenture logo and wordmark',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoadingScreen()));
    await tester.pump(const Duration(milliseconds: 100));

    final painted = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
    expect(
      painted.any((paint) => paint.painter is LogoPainter),
      isTrue,
      reason: 'The code-drawn fist and swoosh should be on screen.',
    );
    expect(find.bySemanticsLabel('oneVenture loading'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text && widget.textSpan?.toPlainText() == 'oneVenture',
      ),
      findsOneWidget,
    );

    // Dispose the looping controllers and the delayed loop start.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion still paints a complete static logo',
      (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(home: LoadingScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final painted = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
    final logo = painted
        .map((paint) => paint.painter)
        .whereType<LogoPainter>()
        .single;
    expect(logo.hand, 1);
    expect(logo.swoosh, 1);
    expect(logo.swooshOpacity, 1);
    expect(logo.bob, 0);

    await tester.pumpWidget(const SizedBox());
  });
}
