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
import '../../core/widgets/smart_image.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';

/// Which review stage opened the detail screen.
enum ReviewStage { lgu, admin }

/// Full reviewer view of one submission.
///
/// It shows every stored field, the owner and contact details, all public
/// images, and the confidential documents with their category, upload date and
/// secure download. Approval and rejection are separated and confirmed.
class SubmissionReviewScreen extends StatefulWidget {
  final int destinationId;
  final ReviewStage stage;
  final String listingName;

  const SubmissionReviewScreen({
    super.key,
    required this.destinationId,
    required this.stage,
    required this.listingName,
  });

  @override
  State<SubmissionReviewScreen> createState() => _SubmissionReviewScreenState();
}

class _SubmissionReviewScreenState extends State<SubmissionReviewScreen> {
  Map<String, dynamic>? _detail;
  bool _loading = true;
  bool _busy = false;
  String? _error;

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
      final detail = widget.stage == ReviewStage.lgu
          ? await ApiClient.instance.getLguSubmission(widget.destinationId)
          : await ApiClient.instance.getAdminSubmission(widget.destinationId);
      if (mounted) setState(() => _detail = detail);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _approve() async {
    final confirmed = await confirmReviewAction(
      context,
      title: 'Approve this submission?',
      message: widget.stage == ReviewStage.lgu
          ? '“${widget.listingName}” will go to the oneVenture Admin for final '
              'approval. The owner is notified.'
          : '“${widget.listingName}” will become visible to travelers. The '
              'owner is notified.',
      confirmLabel: 'Approve',
    );
    if (!confirmed) return;
    await _decide('approved', null);
  }

  Future<void> _reject() async {
    final remarks = await _askRemarks();
    if (remarks == null) return;
    await _decide('rejected', remarks);
  }

  Future<String?> _askRemarks() async {
    final controller = TextEditingController();
    String? validation;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Reject this submission?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The owner receives your reason. Be specific so the listing '
                'can be corrected and submitted again.',
                style: context.text.caption,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('rejection-remarks'),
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
    return result;
  }

  Future<void> _decide(String status, String? remarks) async {
    setState(() => _busy = true);
    try {
      if (widget.stage == ReviewStage.lgu) {
        await ApiClient.instance.reviewLguSubmission(
          widget.destinationId,
          status,
          remarks: remarks,
        );
      } else {
        await ApiClient.instance.reviewSubmission(
          widget.destinationId,
          status,
          remarks: remarks,
        );
      }
      if (!mounted) return;
      showAppSnack(
        context,
        status == 'approved'
            ? widget.stage == ReviewStage.lgu
                ? 'Approved. The owner is notified and the Admin reviews next.'
                : 'Approved. The listing is now visible to travelers.'
            : 'Rejected. The owner received your remarks.',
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
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        backgroundColor: context.appColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text('Submission details', style: context.text.heading),
      ),
      body: _loading
          ? const AppLoading(label: 'Loading submission…')
          : _error != null
              ? AppEmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load this submission',
                  message: _error!,
                  action: AppButton(
                    label: 'Try again',
                    icon: Icons.refresh_rounded,
                    onTap: _load,
                  ),
                )
              : _content(),
    );
  }

  Widget _content() {
    final detail = _detail!;
    final owner = detail['owner'];
    final images = [
      for (final row in (detail['images'] is List
          ? detail['images'] as List
          : const []))
        if (row is Map) ListingImage.fromJson(Map<String, dynamic>.from(row)),
    ];
    final documents = [
      for (final row in (detail['documents'] is List
          ? detail['documents'] as List
          : const []))
        if (row is Map)
          SupportingDocument.fromJson(Map<String, dynamic>.from(row)),
    ];
    final pending = widget.stage == ReviewStage.lgu
        ? detail['lgu_status'] == 'pending'
        : detail['verification_status'] == 'pending';

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 980;
        final side = constraints.maxWidth > 1300
            ? (constraints.maxWidth - 1260) / 2
            : AppSpacing.screenH;
        final details = _detailsCard(detail, owner, documents);
        final media = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _imagesCard(images),
            const SizedBox(height: AppSpacing.md),
            _documentsCard(documents),
          ],
        );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            side,
            AppSpacing.md,
            side,
            AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: details),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(flex: 2, child: media),
                  ],
                )
              else ...[
                details,
                const SizedBox(height: AppSpacing.md),
                media,
              ],
              const SizedBox(height: AppSpacing.lg),
              if (pending)
                _actions()
              else
                AppCard(
                  child: Text(
                    'This submission has already been reviewed. The owner can '
                    'see the current status and any remarks in their account.',
                    style: context.text.captionMuted,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _detailsCard(
    Map<String, dynamic> detail,
    dynamic owner,
    List<SupportingDocument> documents,
  ) {
    final created = DateTime.tryParse(detail['created_at'] as String? ?? '');
    final menu = detail['menu'] is List ? detail['menu'] as List : const [];
    final rates = detail['rates'] is List ? detail['rates'] as List : const [];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              AppBadge(
                label: detail['category'] as String? ?? 'Listing',
                tone: _badgeToneForCategory(
                  detail['category'] as String? ?? '',
                ),
              ),
              AppBadge(
                label: _statusLabel(detail),
                tone: detail['lgu_status'] == 'pending' ||
                        detail['verification_status'] == 'pending'
                    ? BadgeTone.warning
                    : detail['verification_status'] == 'approved'
                        ? BadgeTone.success
                        : BadgeTone.neutral,
              ),
              if (documents.isEmpty)
                const AppBadge(
                  label: 'No documents',
                  tone: BadgeTone.warning,
                )
              else
                AppBadge(
                  label: '${documents.length} document'
                      '${documents.length == 1 ? '' : 's'}',
                  tone: BadgeTone.success,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(detail['name'] as String? ?? '', style: context.text.title),
          const SizedBox(height: AppSpacing.xs),
          _row(Icons.place_outlined, [
            detail['address'] as String?,
            detail['town'] as String?,
          ].whereType<String>().where((v) => v.trim().isNotEmpty).join(', ')),
          _row(
            Icons.schedule_rounded,
            (detail['opening_hours'] as String?)?.trim().isNotEmpty == true
                ? detail['opening_hours'] as String
                : 'Hours not listed',
          ),
          _row(
            Icons.calendar_today_outlined,
            created == null
                ? 'Submission date not recorded'
                : 'Submitted ${formatDateTime(created)}',
          ),
          const Divider(height: AppSpacing.xl),
          Text('Description', style: context.text.bodyStrong),
          const SizedBox(height: AppSpacing.xs),
          Text(
            (detail['description'] as String?)?.trim().isNotEmpty == true
                ? detail['description'] as String
                : 'No description.',
            style: context.text.body,
          ),
          const Divider(height: AppSpacing.xl),
          Text('Owner', style: context.text.bodyStrong),
          const SizedBox(height: AppSpacing.xs),
          Text(
            owner is Map ? (owner['name'] as String? ?? 'Unknown') : 'Unknown',
            style: context.text.body,
          ),
          if (owner is Map && owner['email'] != null)
            _row(Icons.email_outlined, owner['email'] as String),
          if (owner is Map && owner['role'] != null)
            _row(Icons.badge_outlined, owner['role'] as String),
          if ((detail['phone'] as String?)?.trim().isNotEmpty == true)
            _row(Icons.call_outlined, detail['phone'] as String),
          if ((detail['website'] as String?)?.trim().isNotEmpty == true)
            _row(Icons.public_rounded, detail['website'] as String),
          if (menu.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            Text('Menu (${menu.length} items)', style: context.text.bodyStrong),
            const SizedBox(height: AppSpacing.xs),
            for (final item in menu.take(8))
              Text(
                '• ${item['name']} — ₱${item['price_php']}',
                style: context.text.caption,
              ),
          ],
          if (rates.isNotEmpty) ...[
            const Divider(height: AppSpacing.xl),
            Text('Room & rates', style: context.text.bodyStrong),
            const SizedBox(height: AppSpacing.xs),
            for (final rate in rates)
              Text(
                '• ${rate['label']} — ₱${rate['price_per_night_php']} / night',
                style: context.text.caption,
              ),
          ],
          if ((detail['admin_remarks'] as String?)?.trim().isNotEmpty == true ||
              (detail['lgu_remarks'] as String?)?.trim().isNotEmpty == true) ...[
            const Divider(height: AppSpacing.xl),
            Text('Review remarks', style: context.text.bodyStrong),
            const SizedBox(height: AppSpacing.xs),
            Text(
              (detail['admin_remarks'] as String?) ??
                  (detail['lgu_remarks'] as String?) ??
                  '',
              style: context.text.captionIn(context.appColors.coral),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 15, color: context.appColors.textFaint),
            const SizedBox(width: AppSpacing.xs),
            Expanded(child: Text(text, style: context.text.caption)),
          ],
        ),
      );

  Widget _imagesCard(List<ListingImage> images) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Listing photos', style: context.text.bodyStrong),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Public images travelers will see.',
            style: context.text.captionMuted,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (images.isEmpty)
            Text('No photos uploaded.', style: context.text.captionMuted)
          else
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final image in images)
                  InkWell(
                    onTap: () => openImagePreview(
                      context,
                      imageUrl: image.url,
                      caption: image.caption,
                    ),
                    child: ClipRRect(
                      borderRadius: AppRadius.allSm,
                      child: SizedBox(
                        width: 116,
                        height: 88,
                        child: SmartImage(
                          url: image.url,
                          headers: ApiClient.instance.authHeaders,
                          cacheWidth: 400,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _documentsCard(List<SupportingDocument> documents) {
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
                child: Text(
                  'Confidential documents',
                  style: context.text.bodyStrong,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Private to the owner and authorized reviewers. These are never '
            'shown on the public listing.',
            style: context.text.captionMuted,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (documents.isEmpty)
            Text(
              'No supporting document was attached.',
              style: context.text.captionIn(context.appColors.coral),
            )
          else
            for (final document in documents) SecureDocumentTile(document: document),
        ],
      ),
    );
  }

  Widget _actions() {
    return Row(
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
            label: widget.stage == ReviewStage.lgu
                ? 'Accept and send to Admin'
                : 'Approve and publish',
            icon: Icons.check_rounded,
            busy: _busy,
            onTap: _busy ? null : _approve,
          ),
        ),
      ],
    );
  }

  String _statusLabel(Map<String, dynamic> detail) {
    if (detail['verification_status'] == 'approved') return 'Live';
    if (detail['lgu_status'] == 'rejected' ||
        detail['verification_status'] == 'rejected') {
      return 'Rejected';
    }
    if (detail['lgu_status'] == 'pending') return 'Waiting for LGU';
    return 'Waiting for Admin';
  }
}

BadgeTone _badgeToneForCategory(String category) =>
    category == 'Restaurant' || category == 'Cafe'
        ? BadgeTone.food
        : BadgeTone.neutral;
