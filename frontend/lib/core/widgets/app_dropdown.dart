import 'package:flutter/material.dart';

import '../theme/app_type.dart';

/// The app's labelled dropdown.
///
/// Wraps [DropdownButtonFormField] so every select field shares the same
/// typography, chevron, label, and expansion behaviour.
class AppDropdown<T> extends StatelessWidget {
  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final IconData? prefixIcon;
  final bool isExpanded;

  const AppDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.prefixIcon,
    this.isExpanded = true,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T>(
      key: ValueKey<T?>(value),
      initialValue: value,
      isExpanded: isExpanded,
      style: context.text.body,
      icon: const Icon(Icons.expand_more_rounded),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon:
            prefixIcon == null ? null : Icon(prefixIcon, size: 20),
      ),
      items: items,
      onChanged: onChanged,
    );
  }
}
