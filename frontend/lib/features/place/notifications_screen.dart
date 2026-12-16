import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/responsive.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/utils/date_format.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_loading.dart';
import '../../core/widgets/app_page_header.dart';
import '../../data/models.dart';
import '../../data/notification_service.dart';
import '../explore/destination_detail_screen.dart';

/// The owner's notification inbox: LGU and Admin decisions with their remarks.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final NotificationStore _store = NotificationStore.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_store.load());
  }

  Future<void> _open(AppNotification item) async {
    await _store.markRead(item);
    final destinationId = item.destinationId;
    if (!mounted || destinationId == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DestinationDetailScreen(
          destinationId: 'destination-$destinationId',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        backgroundColor: context.appColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text('Notifications', style: context.text.heading),
        actions: [
          if (_store.unread > 0)
            TextButton(
              onPressed: _store.markAllRead,
              child: const Text('Mark all read'),
            ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final items = _store.items;
          if (_store.loading && items.isEmpty) {
            return const AppLoading(label: 'Loading notifications…');
          }
          if (items.isEmpty) {
            return RefreshIndicator(
              onRefresh: _store.refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppSpacing.screenH),
                children: const [
                  SizedBox(height: 80),
                  AppEmptyState(
                    icon: Icons.notifications_none_rounded,
                    title: 'No notifications yet',
                    message:
                        'When an LGU or the oneVenture Admin reviews a listing '
                        'or claim, the decision appears here.',
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: _store.refresh,
            child: ContentClamp(
              maxWidth: ContentWidth.reading,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenH,
                  AppSpacing.md,
                  AppSpacing.screenH,
                  AppSpacing.xxl,
                ),
                children: [
                AppPageHeader(
                  title: 'Review updates',
                  subtitle: _store.unread == 0
                      ? 'All caught up.'
                      : '${_store.unread} unread '
                          '${_store.unread == 1 ? 'notification' : 'notifications'}.',
                ),
                const SizedBox(height: AppSpacing.lg),
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _NotificationCard(
                        item: item,
                        onTap: () => _open(item),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  final AppNotification item;
  final VoidCallback onTap;

  const _NotificationCard({required this.item, required this.onTap});

  String get _typeLabel => switch (item.notificationType) {
        'lgu_approved' => 'LGU approved',
        'admin_approved' => 'Approved',
        'rejected' || 'admin_rejected' => 'Rejected',
        'claim_approved' => 'Claim approved',
        'claim_rejected' => 'Claim rejected',
        _ => 'Update',
      };

  BadgeTone get _tone => item.notificationType.contains('approved')
      ? BadgeTone.success
      : item.notificationType.contains('rejected')
          ? BadgeTone.warning
          : BadgeTone.neutral;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      borderColor: item.isRead ? null : context.appColors.primary,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: (item.isRead ? context.appColors.surfaceAlt : context.appColors.primary)
                  .withValues(alpha: 0.12),
              borderRadius: AppRadius.allSm,
            ),
            child: Icon(
              item.notificationType.contains('rejected')
                  ? Icons.cancel_outlined
                  : Icons.check_circle_outline_rounded,
              size: 19,
              color: item.notificationType.contains('rejected')
                  ? context.appColors.coral
                  : context.appColors.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(item.title, style: context.text.bodyStrong),
                    ),
                    AppBadge(label: _typeLabel, tone: _tone),
                  ],
                ),
                if (item.listingName != null &&
                    item.listingName!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(item.listingName!, style: context.text.label),
                ],
                const SizedBox(height: AppSpacing.xs),
                Text(item.message, style: context.text.caption),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    if (item.createdAt != null)
                      Expanded(
                        child: Text(
                          formatDateTime(item.createdAt!),
                          style: context.text.captionMuted,
                        ),
                      ),
                    if (item.destinationId != null)
                      Text(
                        'View listing',
                        style: context.text.caption.copyWith(
                          color: context.appColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (!item.isRead)
                      Container(
                        margin: const EdgeInsets.only(left: AppSpacing.sm),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: context.appColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
