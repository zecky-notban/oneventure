import 'package:flutter/material.dart';

import '../theme/app_type.dart';

/// The app's search input.
///
/// Owns the clear button so every search surface behaves the same: typing
/// shows a clear affordance, tapping it empties the field and reports the
/// empty query through [onChanged].
class AppSearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hintText;
  final bool autofocus;
  final TextInputAction textInputAction;
  final String clearTooltip;

  const AppSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.hintText,
    this.autofocus = false,
    this.textInputAction = TextInputAction.search,
    this.clearTooltip = 'Clear search',
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return TextField(
          controller: controller,
          onChanged: onChanged,
          style: context.text.body,
          autofocus: autofocus,
          textInputAction: textInputAction,
          decoration: InputDecoration(
            hintText: hintText,
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: clearTooltip,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
        );
      },
    );
  }
}
