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

/// Keeps the Android status/nav bars in step with the active theme.
///
/// Called on every theme change so a dark app never keeps a light status bar
/// (and vice versa). [SystemUiOverlayStyle.lerp] would animate it, but the
/// theme switches rarely enough that an immediate swap reads cleaner.
void _applySystemChrome(ThemeMode mode) {
  final dark = switch (mode) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    // The framework resolves ThemeMode.system against the platform brightness
    // per frame; on Android the transparent status bar works for both, so the
    // icons follow the *last known* platform brightness via the app below.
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
    // A live OS theme flip re-themes MaterialApp on its own (ThemeMode.system
    // resolves per frame); the system chrome, however, needs a nudge.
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

/// Keeps window chrome (background, dialogs, pushed routes) cohesive on
/// desktop and web while leaving every screen free to use the full width.
///
/// The frame itself no longer caps the width — responsive shells and per-screen
/// constraints own that now — it only paints the theme's canvas colour behind
/// everything so a resize never flashes a bare surface.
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
