import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_nav.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/app_loading.dart';
import '../../data/app_store.dart';
import '../../data/auth_service.dart';
import '../admin/admin_shell.dart';
import '../place/place_shell.dart';
import '../shell/shell.dart';
import '../station/station_shell.dart';
import 'login_screen.dart';

/// Top of the widget tree.
///
/// **Signing in is mandatory.** A signed-out app opens on the login wall; the
/// traveler shell only exists behind an account. A persisted session token
/// restores the signed-in state on restart, so returning users go straight to
/// Home. The Admin still gets their own shell.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _wasSignedIn = AuthService.instance.signedIn;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    AuthService.instance.addListener(_onAuthChanged);
    unawaited(_prepare());
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onAuthChanged);
    super.dispose();
  }

  /// Restores the signed-in session and fetches everything from the server
  /// before the first real frame, so the app opens straight onto live data.
  /// Fully online: if the sync cannot reach the backend, the screens show
  /// their loading and retry states rather than cached content.
  Future<void> _prepare() async {
    await AuthService.instance.restoreSession();
    await AppStore.instance.initialize();
    if (!mounted) return;
    setState(() => _ready = true);
  }

  void _onAuthChanged() {
    final signedIn = AuthService.instance.signedIn;
    final flipped = signedIn != _wasSignedIn;
    _wasSignedIn = signedIn;

    if (!mounted) return;
    setState(() {});

    // Signing in from the login wall needs no navigation: the rebuild swaps
    // this gate's child to the shell. Signing out must close any open route
    // (e.g. Profile) and land back on the login wall.
    if (!flipped || signedIn) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      AppNav.instance.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const _SplashGate(key: ValueKey('splash'));
    final auth = AuthService.instance;
    final Widget child;
    if (auth.isAdmin) {
      child = const AdminShell(key: ValueKey('admin-shell'));
    } else if (auth.isLguAdmin) {
      child = const LguShell(key: ValueKey('lgu-shell'));
    } else if (auth.isPlaceOwner) {
      child = const PlaceShell(key: ValueKey('place-shell'));
    } else if (!auth.signedIn) {
      // The login wall: no traveler surface exists behind it.
      child = const LoginScreen(key: ValueKey('login-wall'), gate: true);
    } else {
      child = const SmarTourShell(key: ValueKey('shell'));
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      child: child,
    );
  }
}

/// Brief branded splash while the session and offline cache are restored.
class _SplashGate extends StatelessWidget {
  const _SplashGate({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: AppRadius.allLg,
                boxShadow: AppColors.accentGlow,
              ),
              child: const Icon(
                Icons.travel_explore_rounded,
                color: AppColors.onPrimary,
                size: 34,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            const AppLoading(label: 'Loading your district…'),
          ],
        ),
      ),
    );
  }
}
