import 'package:flutter/material.dart';

import '../theme/app_type.dart';

/// The app's text input.
///
/// Wraps [TextFormField] so every form field shares the same typography,
/// decoration, validation slot, and — for password fields — the same
/// show/hide affordance instead of each screen hand-rolling one.
class AppTextField extends StatefulWidget {
  final TextEditingController? controller;

  /// Floating label. Use this for forms; use [hintText] for auth screens that
  /// rely on a placeholder instead.
  final String? labelText;
  final String? hintText;

  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final String? prefixText;
  final String? suffixText;

  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final TextCapitalization textCapitalization;

  /// Masks the value. When [showObscureToggle] is also true the field renders
  /// the shared eye button that flips the mask.
  final bool obscure;
  final bool showObscureToggle;

  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;

  final int maxLines;
  final bool alignLabelWithHint;
  final bool enabled;
  final bool autofocus;
  final TextInputAction? textInputAction;

  const AppTextField({
    super.key,
    this.controller,
    this.labelText,
    this.hintText,
    this.prefixIcon,
    this.suffixIcon,
    this.prefixText,
    this.suffixText,
    this.keyboardType,
    this.autofillHints,
    this.textCapitalization = TextCapitalization.none,
    this.obscure = false,
    this.showObscureToggle = false,
    this.validator,
    this.onChanged,
    this.onFieldSubmitted,
    this.maxLines = 1,
    this.alignLabelWithHint = false,
    this.enabled = true,
    this.autofocus = false,
    this.textInputAction,
  });

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  late bool _obscure = widget.obscure;

  @override
  Widget build(BuildContext context) {
    final toggle = widget.obscure && widget.showObscureToggle;
    return TextFormField(
      controller: widget.controller,
      initialValue: widget.controller == null ? '' : null,
      obscureText: _obscure,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      maxLines: widget.maxLines,
      keyboardType: widget.keyboardType,
      autofillHints: widget.autofillHints,
      textCapitalization: widget.textCapitalization,
      textInputAction: widget.textInputAction,
      style: context.text.body,
      validator: widget.validator,
      onChanged: widget.onChanged,
      onFieldSubmitted: widget.onFieldSubmitted,
      decoration: InputDecoration(
        labelText: widget.labelText,
        hintText: widget.hintText,
        prefixText: widget.prefixText,
        suffixText: widget.suffixText,
        alignLabelWithHint: widget.alignLabelWithHint,
        prefixIcon:
            widget.prefixIcon == null ? null : Icon(widget.prefixIcon, size: 20),
        suffixIcon: toggle
            ? IconButton(
                icon: Icon(
                  _obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                ),
                tooltip: _obscure ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => _obscure = !_obscure),
              )
            : widget.suffixIcon,
      ),
    );
  }
}
