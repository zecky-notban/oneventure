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
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../data/auth_service.dart';
import '../../data/models.dart';
import '../review/claim_review_screen.dart';

/// Ownership-claim review queue, shared by the two review stages.
///
/// * The LGU Admin sees the claims in their municipality and accepts or
///   rejects the proof of ownership. Accepting does not transfer the place; it
///   sends the claim to the super admin.
/// * The super admin sees only the claims the LGU has accepted. Approving one
///   transfers the place to the claimant.
class PlaceClaimsAdmin extends StatefulWidget {
  const PlaceClaimsAdmin({super.key});

  @override
  State<PlaceClaimsAdmin> createState() => _PlaceClaimsAdminState();
}

class _PlaceClaimsAdminState extends State<PlaceClaimsAdmin> {
  List<PlaceClaim> _claims = const [];
  bool _loading = true;
  bool _pendingOnly = true;
  int? _busyId;
  String? _error;

  bool get _isLgu => AuthService.instance.isLguAdmin;

  /// Whether the signed-in reviewer can decide this claim right now.
  bool _actionable(PlaceClaim claim) =>
      _isLgu ? claim.isAwaitingLgu : claim.isAwaitingAdmin;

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
      final rows = await ApiClient.instance.getPlaceClaims();
      if (!mounted) return;
      setState(() {
        _claims = [
          for (final row in rows)
            PlaceClaim.fromJson(row as Map<String, dynamic>),
        ];
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openDetail(PlaceClaim claim) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ClaimReviewScreen(
          requestId: claim.requestId,
          placeName: claim.placeName,
        ),
      ),
    );
    if (changed == true) await _load();
  }

  Future<void> _review(PlaceClaim claim, String status) async {
    setState(() => _busyId = claim.requestId);
    try {
      await ApiClient.instance.reviewPlaceClaim(claim.requestId, status);
      if (!mounted) return;
      showAppSnack(
        context,
        status == 'approved'
            ? _isLgu
                ? '${claim.placeName} accepted. The super admin will review it next.'
                : '${claim.placeName} transferred to ${claim.requesterName}.'
            : 'Request for ${claim.placeName} rejected.',
      );
      await _load();
      unawaited(AppStore.instance.syncWithServer());
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  List<PlaceClaim> get _visible =>
      _pendingOnly ? _claims.where(_actionable).toList() : _claims;

  @override
  Widget build(BuildContext context) {
    final claims = _visible;
    final pending = _claims.where(_actionable).length;
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.lg,
            AppSpacing.screenH,
            AppSpacing.xl,
          ),
          children: [
            AppPageHeader(
              title: _isLgu ? 'Ownership claims' : 'Place claims',
              subtitle: pending == 0
                  ? _isLgu
                      ? 'No ownership requests are waiting for your municipality.'
                      : 'No claims are waiting for final approval.'
                  : _isLgu
                      ? '$pending ${pending == 1 ? 'request' : 'requests'} '
                          'waiting for your municipality\'s acceptance.'
                      : '$pending ${pending == 1 ? 'claim' : 'claims'} accepted '
                          'by the LGU, waiting for final approval.',
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                ChoiceChip(
                  label: Text('Pending ($pending)'),
                  selected: _pendingOnly,
                  onSelected: (_) => setState(() => _pendingOnly = true),
                ),
                const SizedBox(width: AppSpacing.sm),
                ChoiceChip(
                  label: Text('All (${_claims.length})'),
                  selected: !_pendingOnly,
                  onSelected: (_) => setState(() => _pendingOnly = false),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_loading && _claims.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                child: AppLoading(label: 'Loading claim requests…'),
              )
            else if (_error != null && _claims.isEmpty)
              AppEmptyState(
                icon: Icons.cloud_off_rounded,
                title: 'Could not load claims',
                message: _error!,
                action: AppButton(
                  label: 'Try again',
                  icon: Icons.refresh_rounded,
                  onTap: _load,
                ),
              )
            else if (claims.isEmpty)
              AppEmptyState(
                icon: Icons.task_alt_rounded,
                title: _pendingOnly ? 'Nothing to review' : 'No claims yet',
                message: _isLgu
                    ? _pendingOnly
                        ? 'Ownership requests from Place Owners in your '
                            'municipality will appear here.'
                        : 'Place Owners can ask to take over places in your '
                            'municipality that have no owner yet.'
                    : _pendingOnly
                        ? 'Claims accepted by an LGU Admin appear here for the '
                            'final approval.'
                        : 'No ownership requests have reached this stage yet.',
              )
            else
              for (final claim in claims)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: _ClaimReviewCard(
                    claim: claim,
                    isLgu: _isLgu,
                    actionable: _actionable(claim),
                    busy: _busyId == claim.requestId,
                    onOpen: () => _openDetail(claim),
                    onApprove: () => _review(claim, 'approved'),
                    onReject: () => _review(claim, 'rejected'),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _ClaimReviewCard extends StatelessWidget {
  final PlaceClaim claim;
  final bool isLgu;
  final bool actionable;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const _ClaimReviewCard({
    required this.claim,
    required this.isLgu,
    required this.actionable,
    required this.busy,
    required this.onOpen,
    required this.onApprove,
    required this.onReject,
  });

  (String, BadgeTone) get _stage {
    if (claim.isRejected) return ('Rejected', BadgeTone.warning);
    if (claim.isApproved) return ('Approved', BadgeTone.success);
    if (claim.isAwaitingAdmin) {
      return ('Awaiting admin', BadgeTone.accent);
    }
    return ('Awaiting LGU', BadgeTone.warning);
  }

  @override
  Widget build(BuildContext context) {
    final (stageLabel, stageTone) = _stage;
    final createdAt = claim.createdAt;
    return AppCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      claim.placeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      claim.town.isEmpty
                          ? claim.category
                          : '${claim.category} · ${claim.town}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.captionMuted,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppBadge(label: stageLabel, tone: stageTone),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: context.appColors.surfaceAlt.withValues(alpha: 0.55),
              borderRadius: AppRadius.allMd,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(claim.requesterName ?? 'Place Owner',
                    style: context.text.bodyStrong),
                if (claim.requesterEmail != null)
                  Text(claim.requesterEmail!, style: context.text.captionMuted),
                if (claim.message != null &&
                    claim.message!.trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(claim.message!, style: context.text.caption),
                ],
              ],
            ),
          ),
          if (claim.lguRemarks?.trim().isNotEmpty == true) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'LGU remarks: ${claim.lguRemarks}',
              style: context.text.captionMuted,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  createdAt == null
                      ? 'Submitted'
                      : 'Submitted ${formatDateTime(createdAt)}',
                  style: context.text.captionMuted,
                ),
              ),
              TextButton.icon(
                onPressed: onOpen,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(
                  'Details (${claim.documentCount} doc'
                  '${claim.documentCount == 1 ? '' : 's'})',
                ),
              ),
            ],
          ),
          if (actionable) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Reject',
                    variant: ButtonVariant.destructive,
                    onTap: busy ? null : onReject,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: isLgu ? 'Accept' : 'Approve',
                    icon: Icons.check_rounded,
                    busy: busy,
                    onTap: busy ? null : onApprove,
                  ),
                ),
              ],
            ),
          ] else if (claim.isAwaitingAdmin && isLgu) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Accepted. Waiting for the super admin.',
              style: context.text.captionIn(context.appColors.amber),
            ),
          ] else if (claim.isRejected) ...[
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                claim.reviewedAt == null
                    ? 'Rejected.'
                    : 'Rejected ${formatDateTime(claim.reviewedAt!)}',
                style: context.text.captionMuted,
              ),
            ),
          ] else if (claim.isApproved && claim.reviewedAt != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                'Approved ${formatDateTime(claim.reviewedAt!)}',
                style: context.text.captionMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
