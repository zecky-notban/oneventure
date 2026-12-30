import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_nav.dart';
import '../../core/widgets/loading_screen.dart';
import '../../data/app_store.dart';
import '../../data/auth_service.dart';
import '../admin/admin_shell.dart';
import '../place/place_shell.dart';
import '../shell/shell.dart';
import '../station/station_shell.dart';
import 'login_screen.dart';

/// Enforces the login wall; a persisted session restores straight into its role shell.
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

  /// Restores the session and fetches fresh data before first frame; no cached offline content.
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

    // Signing in swaps the child; signing out must close open routes like Profile.
    if (!flipped || signedIn) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      AppNav.instance.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const LoadingScreen(key: ValueKey('splash'));
    final auth = AuthService.instance;
    final Widget child;
    if (auth.isAdmin) {
      child = const AdminShell(key: ValueKey('admin-shell'));
    } else if (auth.isLguAdmin) {
      child = const LguShell(key: ValueKey('lgu-shell'));
    } else if (auth.isPlaceOwner) {
      child = const PlaceShell(key: ValueKey('place-shell'));
    } else if (!auth.signedIn) {
      child = const LoginScreen(key: ValueKey('login-wall'), gate: true);
    } else {
      child = const OneVentureShell(key: ValueKey('shell'));
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      child: child,
    );
  }
}
