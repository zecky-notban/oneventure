import 'package:flutter/material.dart';

/// Shows a one-line feedback message.
///
/// Every confirmation in the app goes through here, so the wording slot and the
/// themed [SnackBar] stay identical wherever the message comes from.
void showAppSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(_appSnack(message));
}

/// Same as [showAppSnack], for callers that must capture the messenger before
/// popping a route (the context is gone once the route is removed).
void showAppSnackOn(ScaffoldMessengerState messenger, String message) {
  messenger.showSnackBar(_appSnack(message));
}

SnackBar _appSnack(String message) => SnackBar(content: Text(message));
