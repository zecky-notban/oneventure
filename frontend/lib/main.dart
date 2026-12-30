import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'features/auth/auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeController.instance.restore();
  _applySystemChrome(ThemeController.instance.mode);
  runApp(const OneVentureApp());
}

/// Matches Android chrome to [mode] immediately; theme switches are too rare to animate.
void _applySystemChrome(ThemeMode mode) {
  final dark = switch (mode) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    // System resolves per frame; icons follow the last known platform brightness.
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark,
  };
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    ),
  );
}

class OneVentureApp extends StatefulWidget {
  const OneVentureApp({super.key});

  @override
  State<OneVentureApp> createState() => _OneVentureAppState();
}

class _OneVentureAppState extends State<OneVentureApp>
    with WidgetsBindingObserver {
  ThemeMode _lastMode = ThemeController.instance.mode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ThemeController.instance.addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ThemeController.instance.removeListener(_onThemeChanged);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    // OS theme flips re-theme MaterialApp per frame; system chrome needs a nudge.
    if (ThemeController.instance.mode == ThemeMode.system) {
      _applySystemChrome(ThemeMode.system);
    }
  }

  void _onThemeChanged() {
    if (!mounted) return;
    setState(() => _lastMode = ThemeController.instance.mode);
    _applySystemChrome(_lastMode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'oneVenture',
      debugShowCheckedModeBanner: false,
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: _lastMode,
      scrollBehavior: const AppScrollBehavior(),
      builder: (context, child) =>
          AppWindowFrame(child: child ?? const SizedBox.shrink()),
      home: const AuthGate(),
    );
  }
}

/// Paints the theme canvas behind every screen so resizes never flash a bare surface.
class AppWindowFrame extends StatelessWidget {
  final Widget child;

  const AppWindowFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.appColors.background,
      child: child,
    );
  }
}

/// Enables mouse/trackpad drag scrolling because Flutter defaults to touch only.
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
