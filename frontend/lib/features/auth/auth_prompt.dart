import 'package:flutter/material.dart';

import '../../core/widgets/app_dialog.dart';
import '../../data/auth_service.dart';
import 'auth_routes.dart';
import 'login_screen.dart';

/// Confirms an account-gated action with a "Log in / Close" dialog.
///
/// Use this for actions that are pointless without an account, such as rating
/// a place or keeping a planner trip. Returns `true` when the traveler is
/// signed in (or just logged in), and `false` when they close the dialog or
/// back out of Login.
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

/// Makes sure an account exists before an action that saves something.
///
/// Signing in is mandatory at app entry (the login wall), so this is a
/// defensive checkpoint for the rare case a session dies mid-use — e.g. a
/// revoked token. It returns `true` when the Traveler is already signed in or
/// just logged in, and `false` when they backed out.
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
