import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/date_format.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_loading.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/listing_media.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../data/auth_service.dart';
import '../../data/models.dart';

/// Reviewer detail for one ownership claim: claimant, destination, every
/// supporting document, and the stage-appropriate accept/reject actions.
///
/// The municipal LGU Admin decides first; only after that acceptance can the
/// super admin give the final approval that transfers ownership.
class ClaimReviewScreen extends StatefulWidget {
  final int requestId;
  final String placeName;

  const ClaimReviewScreen({
    super.key,
    required this.requestId,
    required this.placeName,
  });

  @override
  State<ClaimReviewScreen> createState() => _ClaimReviewScreenState();
}

class _ClaimReviewScreenState extends State<ClaimReviewScreen> {
  PlaceClaim? _claim;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _isLgu => AuthService.instance.isLguAdmin;

  /// Whether the signed-in reviewer can act on this claim at its stage.
  bool get _canAct {
    final claim = _claim;
    if (claim == null) return false;
    return _isLgu ? claim.isAwaitingLgu : claim.isAwaitingAdmin;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final row = await ApiClient.instance.getPlaceClaim(widget.requestId);
      if (mounted) setState(() => _claim = PlaceClaim.fromJson(row));
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _approve() async {
    final confirmed = await confirmReviewAction(
      context,
      title: _isLgu ? 'Accept this claim?' : 'Approve this claim?',
      message: _isLgu
          ? 'The proof from ${_claim?.requesterName ?? 'the claimant'} looks '
              'valid. The claim moves to the oneVenture Admin for the final '
              'approval; ownership changes only then.'
          : '“${widget.placeName}” will move to '
              '${_claim?.requesterName ?? 'the claimant'}\'s account. The '
              'listing itself is not duplicated.',
      confirmLabel: _isLgu ? 'Accept' : 'Approve',
    );
    if (confirmed) await _decide('approved');
  }

  Future<void> _reject() async {
    final controller = TextEditingController();
    String? validation;
    final remarks = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Reject this claim?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The claimant receives your reason.',
                style: context.text.caption,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('claim-rejection-remarks'),
                controller: controller,
                maxLines: 4,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Reason for rejection',
                  errorText: validation,
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final value = controller.text.trim();
                if (value.isEmpty) {
                  setDialogState(
                    () => validation = 'Enter the reason for rejection.',
                  );
                  return;
                }
                Navigator.of(dialogContext).pop(value);
              },
              child: Text(
                'Reject',
                style: context.text.bodyStrong.copyWith(color: context.appColors.coral),
              ),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (remarks != null) await _decide('rejected', remarks);
  }

  Future<void> _decide(String status, [String? remarks]) async {
    setState(() => _busy = true);
    try {
      await ApiClient.instance.reviewPlaceClaim(
        widget.requestId,
        status,
        remarks: remarks,
      );
      await AppStore.instance.syncWithServer();
      if (!mounted) return;
      showAppSnack(
        context,
        _isLgu
            ? status == 'approved'
                ? 'Claim accepted. The super admin will review it next.'
                : 'Claim rejected. The claimant received your remarks.'
            : status == 'approved'
                ? 'Claim approved. The place is on the claimant\'s account.'
                : 'Claim rejected. The claimant received your remarks.',
      );
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final claim = _claim;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        backgroundColor: context.appColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text('Claim details', style: context.text.heading),
      ),
      body: _loading
          ? const AppLoading(label: 'Loading claim…')
          : _error != null || claim == null
              ? AppEmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load this claim',
                  message: _error ?? 'Claim not found.',
                  action: AppButton(
                    label: 'Try again',
                    icon: Icons.refresh_rounded,
                    onTap: _load,
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 900;
                    final info = _claimCard(claim);
                    final docs = _documentsCard(claim);
                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        AppSpacing.screenH,
                        AppSpacing.md,
                        AppSpacing.screenH,
                        AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (wide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: info),
                                const SizedBox(width: AppSpacing.lg),
                                Expanded(flex: 2, child: docs),
                              ],
                            )
                          else ...[
                            info,
                            const SizedBox(height: AppSpacing.md),
                            docs,
                          ],
                          const SizedBox(height: AppSpacing.lg),
                          if (_canAct)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  _isLgu
                                      ? 'Accepting sends this claim to the '
                                          'oneVenture Admin for the final '
                                          'approval. Ownership is not '
                                          'transferred yet.'
                                      : 'Approving transfers the place to the '
                                          'claimant.',
                                  style: context.text.captionMuted,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Row(
                                  children: [
                                    Expanded(
                                      child: AppButton(
                                        label: 'Reject',
                                        icon: Icons.close_rounded,
                                        variant: ButtonVariant.destructive,
                                        onTap: _busy ? null : _reject,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Expanded(
                                      flex: 2,
                                      child: AppButton(
                                        label: _isLgu
                                            ? 'Accept claim'
                                            : 'Approve claim',
                                        icon: Icons.check_rounded,
                                        busy: _busy,
                                        onTap: _busy ? null : _approve,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          else
                            AppCard(
                              child: Text(
                                claim.isApproved
                                    ? 'This claim was approved. The place is on '
                                        'the claimant\'s account.'
                                    : claim.isRejected
                                        ? 'This claim was rejected. The claimant '
                                            'was notified with the remarks.'
                                        : claim.isAwaitingAdmin
                                            ? 'Accepted by the LGU office. '
                                                'Waiting for the super admin\'s '
                                                'final approval.'
                                            : 'Waiting for the LGU office to '
                                                'accept this claim first.',
                                style: context.text.captionMuted,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }

  Widget _claimCard(PlaceClaim claim) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              AppBadge(
                label: claim.isApproved
                    ? 'Approved'
                    : claim.isRejected
                        ? 'Rejected'
                        : 'Final approval pending',
                tone: claim.isApproved
                    ? BadgeTone.success
                    : claim.isRejected
                        ? BadgeTone.warning
                        : BadgeTone.neutral,
              ),
              AppBadge(
                label: claim.isAwaitingLgu
                    ? 'Awaiting LGU'
                    : claim.lguStatus == 'rejected'
                        ? 'LGU rejected'
                        : 'LGU accepted',
                tone: claim.lguStatus == 'approved'
                    ? BadgeTone.success
                    : claim.lguStatus == 'rejected'
                        ? BadgeTone.warning
                        : BadgeTone.accent,
              ),
              AppBadge(label: claim.category),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(claim.placeName, style: context.text.title),
          Text(
            claim.town.isEmpty ? claim.category : claim.town,
            style: context.text.captionMuted,
          ),
          const Divider(height: AppSpacing.xl),
          Text('Claimant', style: context.text.bodyStrong),
          const SizedBox(height: AppSpacing.xs),
          Text(claim.requesterName ?? 'Place Owner', style: context.text.body),
          if (claim.requesterEmail != null)
            Text(claim.requesterEmail!, style: context.text.caption),
          if (claim.message?.trim().isNotEmpty == true) ...[
            const Divider(height: AppSpacing.xl),
            Text('Message', style: context.text.bodyStrong),
            Text(claim.message!, style: context.text.body),
          ],
          if (claim.lguReviewed) ...[
            const Divider(height: AppSpacing.xl),
            Text('Municipal LGU stage', style: context.text.bodyStrong),
            const SizedBox(height: AppSpacing.xs),
            Text(
              claim.lguStatus == 'approved'
                  ? 'Accepted by the LGU office'
                  : 'Rejected by the LGU office',
              style: context.text.body,
            ),
            if (claim.lguReviewedAt != null)
              Text(
                formatDateTime(claim.lguReviewedAt!),
                style: context.text.captionMuted,
              ),
            if (claim.lguRemarks?.trim().isNotEmpty == true)
              Text(
                'Remarks: ${claim.lguRemarks}',
                style: context.text.captionIn(context.appColors.amber),
              ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text(
            claim.createdAt == null
                ? 'Submitted'
                : 'Submitted ${formatDateTime(claim.createdAt!)}',
            style: context.text.captionMuted,
          ),
          if (claim.reviewRemarks?.trim().isNotEmpty == true) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Remarks: ${claim.reviewRemarks}',
              style: context.text.captionIn(context.appColors.coral),
            ),
          ],
        ],
      ),
    );
  }

  Widget _documentsCard(PlaceClaim claim) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 17,
                color: context.appColors.amber,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text('Supporting documents', style: context.text.bodyStrong),
              ),
              AppBadge(
                label: '${claim.documents.length}',
                tone: claim.documents.isEmpty
                    ? BadgeTone.warning
                    : BadgeTone.success,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Proof of ownership or authorization. Private to the claimant and '
            'authorized reviewers.',
            style: context.text.captionMuted,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (claim.documents.isEmpty)
            Text(
              'No document attached.',
              style: context.text.captionIn(context.appColors.coral),
            )
          else
            for (final document in claim.documents)
              SecureDocumentTile(document: document),
        ],
      ),
    );
  }
}
