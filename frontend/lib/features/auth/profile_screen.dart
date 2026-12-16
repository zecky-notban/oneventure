import 'package:flutter/material.dart';

import '../../core/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/app_theme_selector.dart';
import '../../data/auth_service.dart';
import '../../data/models.dart';
import 'otp_dialog.dart';

/// Manage Profile and Change Password.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _profileForm = GlobalKey<FormState>();
  final _passwordForm = GlobalKey<FormState>();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _emailCtrl;
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _savingProfile = false;
  bool _savingPassword = false;
  String? _profileError;
  String? _passwordError;

  @override
  void initState() {
    super.initState();
    final user = AuthService.instance.current;
    _nameCtrl = TextEditingController(text: user?.name ?? '');
    _emailCtrl = TextEditingController(text: user?.email ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (!_profileForm.currentState!.validate()) return;
    final email = _emailCtrl.text.trim().toLowerCase();
    final emailChanged = email !=
        (AuthService.instance.current?.email ?? '').trim().toLowerCase();
    setState(() {
      _savingProfile = true;
      _profileError = null;
    });
    try {
      // A new address is saved only after its own code is verified.
      var devMode = false;
      if (emailChanged) {
        devMode = await AuthService.instance.requestEmailChangeCode(email);
      }
      if (!mounted) return;
      final verified = emailChanged
          ? await showOtpDialog(
              context,
              email: email,
              title: 'Verify your new email',
              message: 'Enter the 6-digit code we sent to this new address. '
                  'It expires in 10 minutes.',
              devMode: devMode,
              onResend: () =>
                  AuthService.instance.requestEmailChangeCode(email),
              onVerify: (code) => AuthService.instance.updateProfile(
                name: _nameCtrl.text,
                email: email,
                code: code,
              ),
            )
          : true;
      if (!verified) return;
      if (!emailChanged) {
        await AuthService.instance.updateProfile(
          name: _nameCtrl.text,
          email: email,
        );
      }
      if (!mounted) return;
      setState(() {});
      showAppSnack(context, 'Profile updated.');
    } on AuthException catch (e) {
      if (mounted) setState(() => _profileError = e.message);
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _savePassword() async {
    if (!_passwordForm.currentState!.validate()) return;
    setState(() {
      _savingPassword = true;
      _passwordError = null;
    });
    try {
      await AuthService.instance.changePassword(
        currentPassword: _currentCtrl.text,
        newPassword: _newCtrl.text,
      );
      if (!mounted) return;
      _currentCtrl.clear();
      _newCtrl.clear();
      _confirmCtrl.clear();
      showAppSnack(context, 'Password changed.');
    } on AuthException catch (e) {
      setState(() => _passwordError = e.message);
    } finally {
      if (mounted) setState(() => _savingPassword = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.current;
    final initial =
        (user?.name.isNotEmpty ?? false) ? user!.name[0].toUpperCase() : 'T';

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: SafeArea(
        child: ContentClamp(
          maxWidth: ContentWidth.form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.sm,
              AppSpacing.screenH,
              AppSpacing.xxl,
            ),
          children: [
            Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: context.appColors.primaryGradient,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    initial,
                    style: context.text.title.copyWith(color: context.appColors.onPrimary),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.name ?? 'Traveler',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.title,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user?.email ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.captionMuted,
                      ),
                    ],
                  ),
                ),
                AppBadge(
                  label: user?.role.label ?? UserRole.traveler.label,
                  tone: BadgeTone.accent,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            const AppSubpageHeader(
              title: 'Account details',
              subtitle: 'Update the name and email tied to your trips',
            ),
            const SizedBox(height: AppSpacing.md),
            Form(
              key: _profileForm,
              child: AppCard(
                child: Column(
                  children: [
                    AppTextField(
                      controller: _nameCtrl,
                      labelText: 'Full name',
                      prefixIcon: Icons.person_outline_rounded,
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => (v == null || v.trim().length < 2)
                          ? 'Enter your name'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _emailCtrl,
                      labelText: 'Email address',
                      prefixIcon: Icons.mail_outline_rounded,
                      keyboardType: TextInputType.emailAddress,
                      validator: (v) {
                        final value = v ?? '';
                        if (value.trim().isEmpty) return 'Enter your email';
                        if (!AuthService.isValidEmail(value)) {
                          return 'Enter a valid email';
                        }
                        return null;
                      },
                    ),
                    if (_profileError != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _profileError!,
                          style: context.text.captionIn(context.appColors.coral),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    AppButton(
                      label: _savingProfile ? 'Saving…' : 'Save profile',
                      busy: _savingProfile,
                      onTap: _saveProfile,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            const AppSubpageHeader(
              title: 'Change password',
              subtitle: 'Enter your current password, then choose a new one',
            ),
            const SizedBox(height: AppSpacing.md),
            Form(
              key: _passwordForm,
              child: AppCard(
                child: Column(
                  children: [
                    AppTextField(
                      controller: _currentCtrl,
                      labelText: 'Current password',
                      prefixIcon: Icons.lock_outline_rounded,
                      obscure: true,
                      showObscureToggle: true,
                      validator: (v) => (v == null || v.isEmpty)
                          ? 'Enter your current password'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _newCtrl,
                      labelText: 'New password',
                      prefixIcon: Icons.lock_reset_rounded,
                      obscure: true,
                      showObscureToggle: true,
                      validator: (v) => (v == null || v.length < 6)
                          ? 'Use at least 6 characters'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _confirmCtrl,
                      labelText: 'Confirm new password',
                      prefixIcon: Icons.verified_user_outlined,
                      obscure: true,
                      showObscureToggle: true,
                      validator: (v) => v != _newCtrl.text
                          ? 'Passwords do not match'
                          : null,
                    ),
                    if (_passwordError != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _passwordError!,
                          style: context.text.captionIn(context.appColors.coral),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    AppButton(
                      label: _savingPassword ? 'Updating…' : 'Change password',
                      busy: _savingPassword,
                      onTap: _savePassword,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            const AppThemeSelector(),
            const SizedBox(height: AppSpacing.xl),
            AppButton(
              label: 'Log out',
              icon: Icons.logout_rounded,
              variant: ButtonVariant.destructive,
              onTap: AuthService.instance.signOut,
            ),
          ],
          ),
        ),
      ),
    );
  }
}
