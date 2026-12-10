import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/trip_estimator.dart';
import '../../core/widgets/app_button.dart';
import '../../data/pending_arrival.dart';

/// Sends the Traveler's rating: `too_low`, `close`, or `too_much`. Resolves to
/// null on success, or the message to show when the server refused it.
typedef FuelConfirmSubmit = Future<String?> Function(String feedback);

/// Asks how the estimated fuel for the destination just reached compares with
/// what was actually used.
///
/// Kept to the fuel figure and three one-tap answers. Closing the dialog leaves
/// the arrival pending, so the screen can offer it again without losing the
/// segment.
class FuelConfirmDialog extends StatefulWidget {
  final PendingFuelConfirmation pending;
  final FuelConfirmSubmit onSubmit;

  const FuelConfirmDialog({
    super.key,
    required this.pending,
    required this.onSubmit,
  });

  @override
  State<FuelConfirmDialog> createState() => _FuelConfirmDialogState();
}

class _FuelConfirmDialogState extends State<FuelConfirmDialog> {
  bool _saving = false;
  String? _error;

  Future<void> _submit(String feedback) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSubmit(feedback);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
    if (error == null) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.pending;

    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      title: Text('Destination Reached!', style: AppType.title),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(pending.stopName, style: AppType.heading),
              const SizedBox(height: AppSpacing.md),
              Text('Estimated fuel', style: AppType.caption),
              Text(
                TripEstimator.litres(pending.estimatedFuelL),
                style: AppType.title,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Formula estimate, not a measured fill-up.',
                style: AppType.captionMuted,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Compared with what you actually used:',
                style: AppType.bodyStrong,
              ),
              const SizedBox(height: AppSpacing.md),
              AppButton(
                label: 'TOO LOW',
                variant: ButtonVariant.secondary,
                onTap: _saving ? null : () => _submit('too_low'),
              ),
              const SizedBox(height: AppSpacing.sm),
              AppButton(
                label: 'CLOSE',
                busy: _saving,
                onTap: () => _submit('close'),
              ),
              const SizedBox(height: AppSpacing.sm),
              AppButton(
                label: 'TOO MUCH',
                variant: ButtonVariant.secondary,
                onTap: _saving ? null : () => _submit('too_much'),
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _error!,
                  style: AppType.caption.copyWith(color: AppColors.coral),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
