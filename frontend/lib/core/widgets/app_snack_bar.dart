import 'package:flutter/material.dart';

/// Shows a themed one-line feedback message across the app.
void showAppSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(_appSnack(message));
}

/// For callers that capture the messenger before popping a route (the context is then gone).
void showAppSnackOn(ScaffoldMessengerState messenger, String message) {
  messenger.showSnackBar(_appSnack(message));
}

SnackBar _appSnack(String message) => SnackBar(content: Text(message));
