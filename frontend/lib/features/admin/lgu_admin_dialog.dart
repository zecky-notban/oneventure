import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/api_client.dart';
import '../../data/auth_service.dart';

/// Asks the Admin for the new LGU Admin details, then shows the one-time
/// temporary password. The API also emails the same details to the office.
Future<void> showAddLguAdminDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _AddLguAdminDialog(),
  );
}

class _AddLguAdminDialog extends StatefulWidget {
  const _AddLguAdminDialog();

  @override
  State<_AddLguAdminDialog> createState() => _AddLguAdminDialogState();
}

class _AddLguAdminDialogState extends State<_AddLguAdminDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _townCtrl = TextEditingController();

  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _created;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _townCtrl.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ApiClient.instance.createLguAdmin(
        name: _nameCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        municipality: _townCtrl.text.trim(),
      );
      if (mounted) setState(() => _created = result);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final created = _created;
    return AlertDialog(
      backgroundColor: context.appColors.surface,
      title: Text(
        created == null ? 'Add LGU admin' : 'LGU admin created',
        style: context.text.title,
      ),
      content: SingleChildScrollView(
        child: created == null ? _form() : _result(created),
      ),
      actions: created == null
          ? [
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              TextButton(
                key: const Key('lgu-admin-create'),
                onPressed: _busy ? null : _create,
                child: Text(_busy ? 'Creating…' : 'Create'),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ],
    );
  }

  Widget _form() {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The login details are emailed to this office. Share the '
            'temporary password if the email does not arrive.',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            key: const Key('lgu-admin-name'),
            controller: _nameCtrl,
            hintText: 'Office or contact name',
            prefixIcon: Icons.account_balance_outlined,
            textCapitalization: TextCapitalization.words,
            validator: (v) =>
                (v == null || v.trim().length < 2) ? 'Enter a name' : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            key: const Key('lgu-admin-email'),
            controller: _emailCtrl,
            hintText: 'Email address',
            prefixIcon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            validator: (v) {
              final value = v ?? '';
              if (value.trim().isEmpty) return 'Enter an email';
              if (!AuthService.isValidEmail(value)) {
                return 'Enter a valid email';
              }
              return null;
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            key: const Key('lgu-admin-town'),
            controller: _townCtrl,
            hintText: 'Municipality (e.g. Vigan City)',
            prefixIcon: Icons.location_city_outlined,
            textCapitalization: TextCapitalization.words,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Enter a municipality' : null,
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, style: context.text.captionIn(context.appColors.coral)),
          ],
        ],
      ),
    );
  }

  Widget _result(Map<String, dynamic> result) {
    final user = result['user'] as Map<String, dynamic>? ?? const {};
    final password = result['temporary_password'] as String? ?? '';
    final sent = result['email_sent'] == true;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${user['name'] ?? 'LGU Admin'} can now review places in '
          '${user['municipality'] ?? 'the municipality'}.',
          style: context.text.body,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          sent
              ? 'Login details were emailed to ${user['email']}.'
              : 'Email was not sent. Give these details to the office.',
          style: context.text.caption,
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: context.appColors.background,
            borderRadius: AppRadius.allMd,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Email', style: context.text.overline),
              SelectableText('${user['email'] ?? ''}', style: context.text.bodyStrong),
              const SizedBox(height: AppSpacing.sm),
              Text('Temporary password', style: context.text.overline),
              SelectableText(password, style: context.text.bodyStrong),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          label: 'Copy details',
          icon: Icons.copy_rounded,
          variant: ButtonVariant.secondary,
          onTap: () => Clipboard.setData(
            ClipboardData(
              text: 'oneVenture LGU Admin\n'
                  'Email: ${user['email'] ?? ''}\n'
                  'Temporary password: $password',
            ),
          ),
        ),
      ],
    );
  }
}
