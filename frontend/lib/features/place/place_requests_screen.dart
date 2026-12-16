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
import '../../data/models.dart';
import '../../data/place_service.dart';

/// The Place Owner's own claim requests and their review status.
class PlaceRequestsScreen extends StatefulWidget {
  final VoidCallback onBrowse;

  const PlaceRequestsScreen({super.key, required this.onBrowse});

  @override
  State<PlaceRequestsScreen> createState() => _PlaceRequestsScreenState();
}

class _PlaceRequestsScreenState extends State<PlaceRequestsScreen> {
  final PlaceStore _store = PlaceStore.instance;

  @override
  void initState() {
    super.initState();
    // Deferred one frame: the shell's IndexedStack builds every tab at once,
    // and a store notification raised mid-build would mark a sibling dirty.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_store.loadClaims());
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final claims = _store.claims;
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _store.loadClaims,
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
                  title: 'My requests',
                  subtitle: claims.isEmpty
                      ? 'Requests to take over an existing place appear here.'
                      : '${claims.length} '
                          '${claims.length == 1 ? 'request' : 'requests'} so far.',
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_store.claimsLoading && claims.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                    child: AppLoading(label: 'Loading your requests…'),
                  )
                else if (claims.isEmpty)
                  AppEmptyState(
                    icon: Icons.fact_check_outlined,
                    title: 'No requests yet',
                    message:
                        'If a place is already on the map and has no owner, you '
                        'can ask an Admin to transfer it to your account.',
                    action: AppButton(
                      label: 'Find a place',
                      icon: Icons.travel_explore_rounded,
                      onTap: widget.onBrowse,
                    ),
                  )
                else
                  for (final claim in claims)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _ClaimCard(claim: claim),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ClaimCard extends StatelessWidget {
  final PlaceClaim claim;

  const _ClaimCard({required this.claim});

  BadgeTone get _tone => switch (claim.status) {
        'approved' => BadgeTone.success,
        'rejected' => BadgeTone.warning,
        _ => BadgeTone.neutral,
      };

  IconData get _icon => switch (claim.status) {
        'approved' => Icons.check_circle_outline_rounded,
        'rejected' => Icons.cancel_outlined,
        _ => Icons.hourglass_top_rounded,
      };

  String get _statusLabel => switch (claim.status) {
        'approved' => 'Approved',
        'rejected' => 'Rejected',
        _ => 'Pending review',
      };

  @override
  Widget build(BuildContext context) {
    final createdAt = claim.createdAt;
    final reviewedAt = claim.reviewedAt;
    return AppCard(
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
              AppBadge(
                label: _statusLabel,
                tone: _tone,
                icon: _icon,
              ),
            ],
          ),
          if (claim.message != null && claim.message!.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(claim.message!, style: context.text.caption),
          ],
          if (claim.documentCount > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${claim.documentCount} supporting '
              '${claim.documentCount == 1 ? 'document' : 'documents'} attached',
              style: context.text.captionMuted,
            ),
          ],
          if (claim.reviewRemarks != null &&
              claim.reviewRemarks!.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Reviewer remarks: ${claim.reviewRemarks}',
              style: context.text.captionIn(context.appColors.coral),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            createdAt == null
                ? 'Awaiting review'
                : 'Sent ${formatDateTime(createdAt)}',
            style: context.text.captionMuted,
          ),
          if (claim.isApproved && reviewedAt != null)
            Text(
              'Approved ${formatDateTime(reviewedAt)} — now in My places.',
              style: context.text.captionIn(context.appColors.green),
            )
          else if (claim.isRejected)
            Text(
              'The Admin rejected this request.',
              style: context.text.captionIn(context.appColors.coral),
            ),
        ],
      ),
    );
  }
}
