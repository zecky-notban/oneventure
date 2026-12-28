import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_text_field.dart';

/// Asks for the six-digit code sent by email.
///
/// [onVerify] runs inside the dialog so a wrong code shows its message there,
/// next to the field. The dialog closes and returns `true` only after
/// [onVerify] succeeds. [devMode] tells the user the code was printed in the
/// server log instead of emailed.
Future<bool> showOtpDialog(
  BuildContext context, {
  required String email,
  required String title,
  required String message,
  required Future<void> Function(String code) onVerify,
  Future<void> Function()? onResend,
  bool devMode = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _OtpDialog(
      email: email,
      title: title,
      message: message,
      onVerify: onVerify,
      onResend: onResend,
      devMode: devMode,
    ),
  );
  return result == true;
}

class _OtpDialog extends StatefulWidget {
  final String email;
  final String title;
  final String message;
  final Future<void> Function(String code) onVerify;
  final Future<void> Function()? onResend;
  /// The server printed the code in its log instead of emailing it.
  final bool devMode;

  const _OtpDialog({
    required this.email,
    required this.title,
    required this.message,
    required this.onVerify,
    this.onResend,
    this.devMode = false,
  });

  @override
  State<_OtpDialog> createState() => _OtpDialogState();
}

class _OtpDialogState extends State<_OtpDialog> {
  final _codeCtrl = TextEditingController();
  bool _busy = false;
  bool _resending = false;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  static const _devNotice =
      'Email delivery is unavailable. Ask the Admin for your code.';

  @override
  void initState() {
    super.initState();
    if (widget.devMode) _notice = _devNotice;
  }

  Future<void> _verify() async {
    if (_busy) return;
    final code = _codeCtrl.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.onVerify(code);
      if (mounted) Navigator.of(context).pop(true);
    } on Exception catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final resend = widget.onResend;
    if (resend == null || _resending) return;
    setState(() {
      _resending = true;
      _error = null;
      _notice = null;
    });
    try {
      await resend();
      if (mounted) {
        setState(
          () => _notice = widget.devMode
              ? 'A new code is ready. Ask the Admin if it does not arrive.'
              : 'A new code was sent.',
        );
      }
    } on Exception catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title, style: context.text.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.message, style: context.text.captionMuted),
            const SizedBox(height: AppSpacing.xs),
            Text(widget.email, style: context.text.bodyStrong),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              key: const Key('otp-code'),
              controller: _codeCtrl,
              hintText: '6-digit code',
              prefixIcon: Icons.pin_outlined,
              keyboardType: TextInputType.number,
              onFieldSubmitted: (_) => _verify(),
            ),
            if (_notice != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(_notice!, style: context.text.captionIn(context.appColors.green)),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(_error!, style: context.text.captionIn(context.appColors.coral)),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.onResend != null)
          TextButton(
            key: const Key('otp-resend'),
            onPressed: _busy || _resending ? null : _resend,
            child: Text(_resending ? 'Sending…' : 'Resend code'),
          ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('otp-verify'),
          onPressed: _busy ? null : _verify,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Verify'),
        ),
      ],
    );
  }
}
