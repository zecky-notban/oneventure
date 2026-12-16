import 'package:flutter/material.dart';

import '../../core/responsive.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/auth_service.dart';
import 'auth_routes.dart';
import 'forgot_password_screen.dart';
import 'signup_screen.dart';

/// Login screen.
///
/// Signing in is mandatory, so this screen doubles as the app's login wall
/// ([gate] — shown by [AuthGate] whenever no session is restored) and the
/// pushed screen for the few flows that still ask for an account
/// (`ensureSignedIn`). As the wall there is no route to pop back to, so a
/// successful login simply lets the gate swap to the app shell.
class LoginScreen extends StatefulWidget {
  /// Why the Traveler is being asked to log in, shown as a short banner.
  final String? prompt;

  /// True when this screen is the app's login wall rather than a pushed route.
  final bool gate;

  const LoginScreen({super.key, this.prompt, this.gate = false});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    // Walking away mid-request must not sign the Traveler in afterwards.
    AuthService.instance.cancelPendingAuth();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthService.instance.signIn(
        email: _emailCtrl.text,
        password: _passwordCtrl.text,
      );
      // As a pushed screen, popping reveals whatever asked for the login
      // (wizard, destination, profile). As the login wall there is nothing to
      // pop to: AuthGate rebuilds and swaps in the app shell.
      if (!mounted) return;
      if (Navigator.of(context).canPop()) Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openForgotPassword() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: AuthRoutes.forgotPassword),
        builder: (_) => const ForgotPasswordScreen(),
      ),
    );
    if (changed == true && mounted) {
      showAppSnack(context, 'Password changed. Log in with it now.');
    }
  }

  Future<void> _openSignUp() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: AuthRoutes.signup),
        builder: (_) => const SignUpScreen(),
      ),
    );
    if (!mounted) return;
    // Sign-up signs the account in; close Login too so the action that asked
    // for an account can continue. From the login wall there is nothing to
    // close — the gate swaps to the shell on its own.
    if (AuthService.instance.signedIn && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        backgroundColor: context.appColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        // The login wall is the app's entry screen: there is nothing behind
        // it to go back to.
        automaticallyImplyLeading: !widget.gate,
        leading: widget.gate ? null : const BackButton(),
      ),
      body: SafeArea(
        child: Center(
          child: ContentClamp(
            maxWidth: ContentWidth.form,
            child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.xxl,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Brand(),
                  const SizedBox(height: AppSpacing.xxl),
                  Text('Welcome back', style: context.text.display),
                  const SizedBox(height: AppSpacing.md),
                  if (widget.prompt != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    _PromptBanner(message: widget.prompt!),
                  ],
                  const SizedBox(height: AppSpacing.xl),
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
                    autofillHints: const [AutofillHints.password],
                    obscure: true,
                    showObscureToggle: true,
                    validator: (v) =>
                        (v == null || v.isEmpty) ? 'Enter your password' : null,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      key: const Key('forgot-password-link'),
                      onPressed: _busy ? null : _openForgotPassword,
                      child: const Text('Forgot password?'),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      _error!,
                      style: context.text.captionIn(context.appColors.coral),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  AppButton(
                    label: _busy ? 'Logging in…' : 'Login',
                    busy: _busy,
                    onTap: _submit,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          "Don't have an account? ",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.label,
                        ),
                      ),
                      GestureDetector(
                        onTap: _busy ? null : _openSignUp,
                        child: Semantics(
                          button: true,
                          child: Text(
                            'Sign Up',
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

/// oneVenture wordmark, used by both auth screens.
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            gradient: context.appColors.primaryGradient,
            borderRadius: AppRadius.allLg,
            boxShadow: context.appColors.accentGlow,
          ),
          child: Icon(
            Icons.travel_explore_rounded,
            color: context.appColors.onPrimary,
            size: 34,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text('oneVenture', style: context.text.display),
      ],
    );
  }
}

/// Explains why the Traveler was asked to log in, e.g. before saving a trip.
class _PromptBanner extends StatelessWidget {
  final String message;

  const _PromptBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      color: context.appColors.primary.withValues(alpha: 0.07),
      borderColor: context.appColors.primary.withValues(alpha: 0.25),
      child: Row(
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: 18,
            color: context.appColors.primary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(message, style: context.text.caption)),
        ],
      ),
    );
  }
}

