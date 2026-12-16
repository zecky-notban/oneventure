import 'package:flutter/material.dart';

import '../../core/responsive.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/auth_service.dart';
import '../../data/models.dart';
import 'otp_dialog.dart';

/// Sign-up screen — creates an account and signs in immediately.
class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _busy = false;
  String? _error;

  /// Public sign-up makes Travelers and Place Owners. LGU Admin accounts are
  /// created by the oneVenture Admin.
  UserRole _accountType = UserRole.traveler;

  @override
  void dispose() {
    // Walking away mid-request must not sign the Traveler in afterwards.
    AuthService.instance.cancelPendingAuth();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final email = _emailCtrl.text.trim().toLowerCase();
    setState(() {
      _busy = true;
      _error = null;
    });
    var devMode = false;
    try {
      devMode = await AuthService.instance.requestSignupCode(email);
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);

    final verified = await showOtpDialog(
      context,
      email: email,
      title: 'Verify your email',
      message: 'Enter the 6-digit code we sent. It expires in 10 minutes.',
      devMode: devMode,
      onResend: () => AuthService.instance.requestSignupCode(email),
      onVerify: (code) => AuthService.instance.signUp(
        name: _nameCtrl.text,
        email: email,
        password: _passwordCtrl.text,
        accountType: _accountType,
        code: code,
      ),
    );
    // Sign-up lands signed in; pop back to Login, which then closes itself
    // so the action the Traveler started can continue.
    if (!mounted || !verified) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(leading: const BackButton()),
      body: SafeArea(
        child: Center(
          child: ContentClamp(
            maxWidth: ContentWidth.form,
            child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.lg,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Create your account', style: context.text.display),
                  const SizedBox(height: AppSpacing.lg),
                  Text('I am a', style: context.text.overline),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: _AccountTypeOption(
                          selected: _accountType == UserRole.traveler,
                          icon: Icons.person_pin_circle_outlined,
                          title: 'Traveler',
                          subtitle: 'Plan and track trips',
                          onTap: _busy
                              ? null
                              : () => setState(
                                    () => _accountType = UserRole.traveler,
                                  ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: _AccountTypeOption(
                          selected: _accountType == UserRole.placeOwner,
                          icon: Icons.storefront_outlined,
                          title: 'Place owner',
                          subtitle: 'Manage a restaurant or transient',
                          onTap: _busy
                              ? null
                              : () => setState(
                                    () => _accountType = UserRole.placeOwner,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppTextField(
                    controller: _nameCtrl,
                    hintText: 'Full name',
                    prefixIcon: Icons.person_outline_rounded,
                    textCapitalization: TextCapitalization.words,
                    validator: (v) => (v == null || v.trim().length < 2)
                        ? 'Enter your name'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                    controller: _emailCtrl,
                    hintText: 'Email address',
                    prefixIcon: Icons.mail_outline_rounded,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    validator: (v) {
                      final value = v ?? '';
                      if (value.trim().isEmpty) return 'Enter your email';
                      if (!AuthService.isValidEmail(value)) {
                        return 'Enter a valid email';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                    controller: _passwordCtrl,
                    hintText: 'Password',
                    prefixIcon: Icons.lock_outline_rounded,
                    autofillHints: const [AutofillHints.newPassword],
                    obscure: true,
                    showObscureToggle: true,
                    validator: (v) {
                      final value = v ?? '';
                      if (value.length < 6) return 'Use at least 6 characters';
                      return null;
                    },
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _PasswordStrength(password: _passwordCtrl.text),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                    controller: _confirmCtrl,
                    hintText: 'Confirm password',
                    prefixIcon: Icons.lock_reset_rounded,
                    obscure: true,
                    showObscureToggle: true,
                    validator: (v) =>
                        v != _passwordCtrl.text ? 'Passwords do not match' : null,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(_error!, style: context.text.captionIn(context.appColors.coral)),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  AppButton(
                    label: _busy ? 'Creating account…' : 'Create Account',
                    busy: _busy,
                    onTap: _submit,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          'Already have an account? ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.label,
                        ),
                      ),
                      GestureDetector(
                        onTap:
                            _busy ? null : () => Navigator.of(context).pop(),
                        child: Semantics(
                          button: true,
                          child: Text(
                            'Login',
                            style: context.text.labelIn(context.appColors.primary)
                                .copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// Live password strength meter (length + variety heuristic).
class _PasswordStrength extends StatelessWidget {
  final String password;
  const _PasswordStrength({required this.password});

  int get _score {
    var score = 0;
    if (password.length >= 6) score++;
    if (password.length >= 10) score++;
    if (RegExp(r'[A-Z]').hasMatch(password) ||
        RegExp(r'[0-9]').hasMatch(password)) {
      score++;
    }
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) score++;
    return score;
  }

  @override
  Widget build(BuildContext context) {
    const labels = ['Too short', 'Weak', 'Fair', 'Good', 'Strong'];
    final colors = [
      context.appColors.textFaint,
      context.appColors.coral,
      context.appColors.amber,
      context.appColors.primary,
      context.appColors.green,
    ];
    final score = _score;
    final empty = password.isEmpty;
    final color = empty ? context.appColors.textFaint : colors[score];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: empty || i >= score
                        ? context.appColors.surfaceAlt
                        : colors[score],
                    borderRadius: AppRadius.allPill,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          empty ? 'Password strength' : labels[score],
          style: context.text.caption.copyWith(color: color),
        ),
      ],
    );
  }
}
/// Selectable card for the account type. Two options fit side by side, so the
/// sign-up screen stays one short column on a phone.
class _AccountTypeOption extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _AccountTypeOption({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        borderRadius: AppRadius.allMd,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.allMd,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: selected
                  ? context.appColors.primary.withValues(alpha: 0.07)
                  : context.appColors.surface,
              borderRadius: AppRadius.allMd,
              border: Border.all(
                color: selected ? context.appColors.primary : context.appColors.cardBorder,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? context.appColors.primary : context.appColors.textFaint,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(title, style: context.text.bodyStrong),
                const SizedBox(height: 2),
                Text(subtitle, style: context.text.captionMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
