import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/core/widgets/loading_screen.dart';

void main() {
  testWidgets('the splash draws the oneVenture logo and wordmark',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoadingScreen()));
    await tester.pump(const Duration(milliseconds: 100));

    final logo = tester.widget<Image>(find.byType(Image));
    final provider = logo.image as AssetImage;
    expect(provider.assetName, 'assets/images/logo_mark.png');
    expect(find.bySemanticsLabel('oneVenture loading'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text && widget.textSpan?.toPlainText() == 'oneVenture',
      ),
      findsOneWidget,
    );

    // Dispose the looping controllers.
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

    final logo = tester.widget<Image>(find.byType(Image));
    expect((logo.image as AssetImage).assetName, 'assets/images/logo_mark.png');
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(progress.value, 1);

    await tester.pumpWidget(const SizedBox());
  });
}
