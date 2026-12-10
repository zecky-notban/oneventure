import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'auth_service.dart';
import 'models.dart';

/// The signed-in owner's in-app notification inbox.
///
/// Notifications are written by the backend on every LGU or Admin review
/// decision. This store only reads them and tracks the unread badge.
class NotificationStore extends ChangeNotifier {
  NotificationStore._() {
    _accountEmail = AuthService.instance.current?.email;
    AuthService.instance.addListener(_onAuthChanged);
  }

  static final NotificationStore instance = NotificationStore._();

  List<AppNotification> _items = const [];
  int _unread = 0;
  bool _loading = false;
  String? _error;
  String? _accountEmail;

  List<AppNotification> get items => List.unmodifiable(_items);
  int get unread => _unread;
  bool get loading => _loading;
  String? get error => _error;

  void _onAuthChanged() {
    final email = AuthService.instance.current?.email;
    if (email == _accountEmail) return;
    _accountEmail = email;
    _items = const [];
    _unread = 0;
    _loading = false;
    _error = null;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _items = const [];
    _unread = 0;
    _loading = false;
    _error = null;
  }

  Future<void> refresh() async {
    if (!AuthService.instance.signedIn) return;
    try {
      final rows = await ApiClient.instance.getNotifications();
      _items = [
        for (final row in rows)
          AppNotification.fromJson(row as Map<String, dynamic>),
      ];
      _unread = _items.where((item) => !item.isRead).length;
      _error = null;
    } on ApiException catch (error) {
      _error = error.message;
    }
    notifyListeners();
  }

  Future<void> load() async {
    _loading = true;
    notifyListeners();
    await refresh();
    _loading = false;
    notifyListeners();
  }

  Future<void> markRead(AppNotification item) async {
    if (item.isRead) return;
    try {
      await ApiClient.instance.markNotificationRead(item.notificationId);
      _items = [
        for (final row in _items)
          if (row.notificationId == item.notificationId)
            AppNotification(
              notificationId: row.notificationId,
              title: row.title,
              message: row.message,
              notificationType: row.notificationType,
              relatedEntityId: row.relatedEntityId,
              isRead: true,
              createdAt: row.createdAt,
              listingName: row.listingName,
              destinationId: row.destinationId,
            )
          else
            row,
      ];
      _unread = _items.where((row) => !row.isRead).length;
      notifyListeners();
    } on ApiException {
      // The badge corrects itself on the next refresh.
    }
  }

  Future<void> markAllRead() async {
    try {
      await ApiClient.instance.markAllNotificationsRead();
      _items = [
        for (final row in _items)
          AppNotification(
            notificationId: row.notificationId,
            title: row.title,
            message: row.message,
            notificationType: row.notificationType,
            relatedEntityId: row.relatedEntityId,
            isRead: true,
            createdAt: row.createdAt,
            listingName: row.listingName,
            destinationId: row.destinationId,
          ),
      ];
      _unread = 0;
      notifyListeners();
    } on ApiException {
      // Keep the last known state.
    }
  }
}
