import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneventure/features/auth/otp_dialog.dart';

void main() {
  /// Opens the dialog over a bare screen so the notice/error text can be
  /// inspected while the dialog is still up.
  Future<void> open(
    WidgetTester tester, {
    required Future<void> Function() onResend,
    bool devMode = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showOtpDialog(
                context,
                email: 'traveler@test.ph',
                title: 'Verify your email',
                message: 'Enter the 6-digit code we sent.',
                devMode: devMode,
                onResend: onResend,
                onVerify: (_) async {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('resending reports that a new code was sent', (tester) async {
    var resent = 0;
    await open(tester, onResend: () async => resent++);

    await tester.tap(find.byKey(const Key('otp-resend')));
    await tester.pumpAndSettle();

    expect(resent, 1);
    expect(find.text('A new code was sent.'), findsOneWidget);
  });

  testWidgets('unavailable email points to the Admin without internals',
      (tester) async {
    await open(tester, devMode: true, onResend: () async {});

    expect(
      find.text('Email delivery is unavailable. Ask the Admin for your code.'),
      findsOneWidget,
    );
    expect(find.textContaining('backend log'), findsNothing);

    await tester.tap(find.byKey(const Key('otp-resend')));
    await tester.pumpAndSettle();

    expect(
      find.text('A new code is ready. Ask the Admin if it does not arrive.'),
      findsOneWidget,
    );
  });

  testWidgets('a refused resend shows the server reason', (tester) async {
    // This is the failure that used to look like nothing happened: the
    // provider refused the message and the dialog now says why.
    await open(
      tester,
      onResend: () async => throw Exception(
        'The mail server rejected the login. Check SMTP_USER and '
        'SMTP_PASSWORD.',
      ),
    );

    await tester.tap(find.byKey(const Key('otp-resend')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('mail server rejected the login'),
      findsOneWidget,
    );
  });
}
