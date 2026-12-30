import 'package:flutter/material.dart';

import '../../core/widgets/app_dialog.dart';
import '../../data/auth_service.dart';
import 'auth_routes.dart';
import 'login_screen.dart';

/// Confirms an account-gated action; returns true when signed in, false if dismissed or backed out.
Future<bool> confirmLogin(
  BuildContext context, {
  required String message,
  String title = 'Log in required',
}) async {
  if (AuthService.instance.signedIn) return true;

  final wantsLogin = await showConfirmDialog(
    context,
    title: title,
    message: message,
    icon: Icons.lock_outline_rounded,
    confirmLabel: 'Log in',
    cancelLabel: 'Close',
  );

  if (!wantsLogin || !context.mounted) return false;
  return ensureSignedIn(context, reason: message);
}

/// Defensive sign-in checkpoint for a session dying mid-use, e.g. a revoked token.
Future<bool> ensureSignedIn(BuildContext context, {String? reason}) async {
  final auth = AuthService.instance;
  if (auth.signedIn) return true;

  final result = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      settings: const RouteSettings(name: AuthRoutes.login),
      builder: (_) => LoginScreen(prompt: reason),
    ),
  );
  return result == true && auth.signedIn;
}
