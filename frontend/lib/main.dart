import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/theme/app_colors.dart';
import 'core/theme/app_spacing.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.background,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const OneVentureApp());
}

class OneVentureApp extends StatelessWidget {
  const OneVentureApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'oneVenture',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      scrollBehavior: const AppScrollBehavior(),
      builder: (context, child) =>
          AppWindowFrame(child: child ?? const SizedBox.shrink()),
      home: const AuthGate(),
    );
  }
}

/// Keeps the phone-first UI a readable width in a browser or desktop window.
///
/// Every screen is laid out for a handset: one column with
/// [AppSpacing.screenH] gutters and a floating bottom bar pinned to the edges
/// of the window. A browser window is three or four times wider, so without a
/// ceiling the gutters stretch to the window, the bottom bar spans the monitor
/// and the hero banner turns into a letterbox.
///
/// Applied through `MaterialApp.builder`, so pushed routes and dialogs are
/// framed too. A window narrower than [AppSpacing.maxContentWidth] is already
/// phone-sized, so the child fills it exactly as it did before and nothing
/// about the layout on a handset changes.
class AppWindowFrame extends StatelessWidget {
  final Widget child;

  const AppWindowFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth <= AppSpacing.maxContentWidth) return child;
          return Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: AppSpacing.maxContentWidth,
              height: constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : null,
              child: child,
            ),
          );
        },
      ),
    );
  }
}

/// Lets a mouse drag scroll a list, which is how a browser is used.
///
/// Flutter's default only accepts a finger, so the horizontal carousels on Home
/// cannot be dragged with a mouse: the wheel scrolls vertically at best. That
/// leaves cards past the first two unreachable on a desktop. Adding the mouse,
/// trackpad and pen keeps the finger gesture a phone already has and applies
/// the same drag to the pointer the window actually has.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      };
}
