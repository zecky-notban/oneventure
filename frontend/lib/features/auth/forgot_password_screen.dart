import 'package:flutter/material.dart';

import '../../core/responsive.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/auth_service.dart';

/// Forgot password: email a six-digit code, then set a new password.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailForm = GlobalKey<FormState>();
  final _resetForm = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _codeSent = false;
  bool _busy = false;
  /// The server printed the code in its log instead of emailing it.
  bool _devMode = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (_busy || !_emailForm.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final devMode =
          await AuthService.instance.requestPasswordReset(_emailCtrl.text);
      if (mounted) {
        setState(() {
          _codeSent = true;
          _devMode = devMode;
        });
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (_busy || !_resetForm.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthService.instance.resetPassword(
        email: _emailCtrl.text,
        code: _codeCtrl.text,
        newPassword: _passwordCtrl.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(title: const Text('Forgot password')),
      body: SafeArea(
        child: Center(
          child: ContentClamp(
            maxWidth: ContentWidth.form,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.lg,
                AppSpacing.screenH,
                AppSpacing.xxl,
              ),
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Reset your password', style: context.text.display),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _codeSent
                    ? 'Enter the 6-digit code we sent, then choose a new '
                        'password.'
                    : 'Enter the email on your account. We will send a '
                        '6-digit code.',
                style: context.text.captionMuted,
              ),
              const SizedBox(height: AppSpacing.xl),
              AppCard(
                child: Column(
                  children: [
                    Form(
                      key: _emailForm,
                      child: AppTextField(
                        key: const Key('forgot-email'),
                        controller: _emailCtrl,
                        hintText: 'Email address',
                        prefixIcon: Icons.mail_outline_rounded,
                        keyboardType: TextInputType.emailAddress,
                        enabled: !_codeSent,
                        validator: (v) {
                          final value = v ?? '';
                          if (value.trim().isEmpty) return 'Enter your email';
                          if (!AuthService.isValidEmail(value)) {
                            return 'Enter a valid email';
                          }
                          return null;
                        },
                      ),
                    ),
                    if (_codeSent) ...[
                      const SizedBox(height: AppSpacing.md),
                      Form(
                        key: _resetForm,
                        child: Column(
                          children: [
                            AppTextField(
                              key: const Key('forgot-code'),
                              controller: _codeCtrl,
                              hintText: '6-digit code',
                              prefixIcon: Icons.pin_outlined,
                              keyboardType: TextInputType.number,
                              validator: (v) =>
                                  (v?.trim().length ?? 0) != 6
                                      ? 'Enter the 6-digit code'
                                      : null,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppTextField(
                              key: const Key('forgot-password'),
                              controller: _passwordCtrl,
                              hintText: 'New password',
                              prefixIcon: Icons.lock_outline_rounded,
                              obscure: true,
                              showObscureToggle: true,
                              validator: (v) => (v?.length ?? 0) < 6
                                  ? 'Use at least 6 characters'
                                  : null,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppTextField(
                              key: const Key('forgot-confirm'),
                              controller: _confirmCtrl,
                              hintText: 'Confirm new password',
                              prefixIcon: Icons.lock_reset_rounded,
                              obscure: true,
                              showObscureToggle: true,
                              validator: (v) => v != _passwordCtrl.text
                                  ? 'Passwords do not match'
                                  : null,
                              onFieldSubmitted: (_) => _reset(),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(_error!, style: context.text.captionIn(context.appColors.coral)),
              ],
              if (_devMode) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Dev mode: the code is printed in the backend log, not '
                  'emailed.',
                  style: context.text.captionMuted,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                key: Key(_codeSent ? 'forgot-reset' : 'forgot-send'),
                label: _busy
                    ? 'Please wait…'
                    : _codeSent
                        ? 'Reset password'
                        : 'Send code',
                busy: _busy,
                onTap: _codeSent ? _reset : _sendCode,
              ),
              if (_codeSent) ...[
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: 'Use a different email',
                  variant: ButtonVariant.ghost,
                  onTap: _busy
                      ? null
                      : () => setState(() {
                            _codeSent = false;
                            _codeCtrl.clear();
                            _error = null;
                          }),
                ),
              ],
            ],
          ),
          ),
        ),
        ),
      ),
    );
  }
}
