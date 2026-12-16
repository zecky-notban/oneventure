import 'dart:async';

import 'package:flutter/material.dart';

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
import '../../data/models.dart';
import '../review/submission_review_screen.dart';

/// Final review stage. Only places already accepted by their municipal LGU
/// Admin are listed here; approving one makes it visible to travelers.
class AdminSubmissionsScreen extends StatefulWidget {
  const AdminSubmissionsScreen({super.key});

  @override
  State<AdminSubmissionsScreen> createState() => _AdminSubmissionsScreenState();
}

class _AdminSubmissionsScreenState extends State<AdminSubmissionsScreen> {
  List<Destination> _items = const [];
  bool _loading = true;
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
      final rows = await ApiClient.instance.getPendingSubmissions();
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
          stage: ReviewStage.admin,
          listingName: place.name,
        ),
      ),
    );
    if (changed == true) {
      await _load();
      await AppStore.instance.syncWithServer();
    }
  }

  Future<void> _review(Destination place, String status) async {
    final id = place.serverId;
    if (id == null) return;
    setState(() => _busy.add(id));
    try {
      await ApiClient.instance.reviewSubmission(id, status);
      await _load();
      await AppStore.instance.syncWithServer();
      if (!mounted) return;
      showAppSnack(
        context,
        status == 'approved'
            ? '“${place.name}” is now visible to travelers.'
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
              title: 'Submissions',
              subtitle: _items.isEmpty
                  ? 'Places accepted by an LGU Admin appear here for final '
                      'approval.'
                  : '${_items.length} '
                      '${_items.length == 1 ? 'place' : 'places'} waiting for '
                      'final approval.',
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
            else if (_items.isEmpty)
              const AppEmptyState(
                icon: Icons.fact_check_outlined,
                title: 'Nothing to review',
                message: 'Places accepted by their LGU Admin will appear here.',
              )
            else
              for (final place in _items)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: _SubmissionCard(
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

class _SubmissionCard extends StatelessWidget {
  final Destination place;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const _SubmissionCard({
    required this.place,
    required this.busy,
    required this.onOpen,
    required this.onApprove,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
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
              const AppBadge(label: 'LGU accepted', tone: BadgeTone.success),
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
                  label: 'Approve',
                  icon: Icons.check_rounded,
                  busy: busy,
                  onTap: busy ? null : onApprove,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Approving makes this place visible to travelers.',
            style: context.text.captionMuted,
          ),
        ],
      ),
    );
  }
}
