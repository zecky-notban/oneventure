import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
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
import '../review/submission_review_screen.dart';

/// First review stage: places submitted inside the signed-in LGU Admin's
/// municipality. Accepting a place does not publish it yet — the super admin
/// still has to give the final approval.
class LguReviewScreen extends StatefulWidget {
  const LguReviewScreen({super.key});

  @override
  State<LguReviewScreen> createState() => _LguReviewScreenState();
}

class _LguReviewScreenState extends State<LguReviewScreen> {
  List<Destination> _items = const [];
  bool _loading = true;
  bool _pendingOnly = true;
  String? _error;
  final Set<int> _busy = {};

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
      final rows = await ApiClient.instance.getLguSubmissions(status: 'all');
      _items = [
        for (final row in rows)
          AppStore.destinationFromServer(row as Map<String, dynamic>),
      ];
    } on ApiException catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openDetail(Destination place) async {
    final id = place.serverId;
    if (id == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SubmissionReviewScreen(
          destinationId: id,
          stage: ReviewStage.lgu,
          listingName: place.name,
        ),
      ),
    );
    if (changed == true) await _load();
  }

  Future<void> _review(Destination place, String status) async {
    final id = place.serverId;
    if (id == null) return;
    setState(() => _busy.add(id));
    try {
      await ApiClient.instance.reviewLguSubmission(id, status);
      await _load();
      if (!mounted) return;
      showAppSnack(
        context,
        status == 'approved'
            ? '“${place.name}” accepted. The super admin will review it next.'
            : '“${place.name}” rejected.',
      );
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final municipality = AuthService.instance.municipality;
    final visible = _pendingOnly
        ? _items.where((place) => place.isAwaitingLgu).toList()
        : _items;
    final pending = _items.where((place) => place.isAwaitingLgu).length;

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
              title: 'LGU review',
              subtitle: municipality == null || municipality.isEmpty
                  ? 'Places submitted in your municipality appear here.'
                  : '$pending ${pending == 1 ? 'place' : 'places'} waiting for '
                      '$municipality approval.',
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
                  label: const Text('All'),
                  selected: !_pendingOnly,
                  onSelected: (_) => setState(() => _pendingOnly = false),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_loading && _items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                child: AppLoading(label: 'Loading submissions…'),
              )
            else if (_error != null && _items.isEmpty)
              AppEmptyState(
                icon: Icons.cloud_off_rounded,
                title: 'Could not load submissions',
                message: _error!,
                action: AppButton(
                  label: 'Try again',
                  icon: Icons.refresh_rounded,
                  onTap: _load,
                ),
              )
            else if (visible.isEmpty)
              AppEmptyState(
                icon: Icons.fact_check_outlined,
                title: _pendingOnly ? 'Nothing to review' : 'No submissions yet',
                message: _pendingOnly
                    ? 'New places in your municipality will appear here.'
                    : 'Places submitted in your municipality appear here.',
              )
            else
              for (final place in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: _ReviewCard(
                    place: place,
                    busy: _busy.contains(place.serverId),
                    onOpen: () => _openDetail(place),
                    onApprove: () => _review(place, 'approved'),
                    onReject: () => _review(place, 'rejected'),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  final Destination place;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const _ReviewCard({
    required this.place,
    required this.busy,
    required this.onOpen,
    required this.onApprove,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final (label, tone) = switch (place) {
      _ when place.isAwaitingLgu => ('Waiting for LGU', BadgeTone.warning),
      _ when place.isAwaitingAdmin => ('Sent to admin', BadgeTone.neutral),
      _ when place.isLive => ('Live', BadgeTone.success),
      _ when place.isRejected => ('Rejected', BadgeTone.warning),
      _ => ('Submitted', BadgeTone.neutral),
    };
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
                      place.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${place.category} · ${place.town}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.captionMuted,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppBadge(label: label, tone: tone),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            onPressed: onOpen,
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Review details, photos, and documents'),
          ),
          if (place.description.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              place.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.caption,
            ),
          ],
          if (place.isAwaitingLgu) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Reject',
                    variant: ButtonVariant.secondary,
                    onTap: busy ? null : onReject,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: 'Accept',
                    icon: Icons.check_rounded,
                    busy: busy,
                    onTap: busy ? null : onApprove,
                  ),
                ),
              ],
            ),
          ] else if (place.isAwaitingAdmin) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Accepted. Waiting for the super admin.',
              style: context.text.captionIn(context.appColors.amber),
            ),
          ],
        ],
      ),
    );
  }
}
